import StageKit
import Testing

@MainActor
private protocol Counting: AnyObject {
    var starts: [SessionID] { get }
    var stops: Int { get }
}

private final class Counter: Counting, Service {
    var starts: [SessionID] = []
    var stops = 0

    func start(in session: SessionID) { starts.append(session) }
    func stop() { stops += 1 }
}

@MainActor
private final class ProbeView {
    let read: () -> any Counting
    init(read: @escaping () -> any Counting) { self.read = read }
}

private enum Selection { case first, second, both, empty, namedPair, secondary }

@MainActor
private final class SelectionState: StageState {
    var selection: Selection = .empty
}

private extension Services {
    var primaryCounter: ServiceEntry<any Counting> { service() }
    var secondaryCounter: ServiceEntry<any Counting> { service() }
}

@MainActor
@Component
private final class IMCounterComponent {
    @Injected(\.primaryCounter) private var counter
    var view: ProbeView { ProbeView { self.counter } }
}

@MainActor
@Component("second")
private final class Second {
    @Injected private var counter: any Counting
    var view: ProbeView { ProbeView { self.counter } }
}

@MainActor
@Component("alternative-counter")
private final class Secondary {
    @Injected(\.secondaryCounter) private var counter

    func bind(_ context: Context) {
        #expect(context.service(\.secondaryCounter) === counter)
        #expect(context.service(\.primaryCounter) == nil)
    }

    var view: ProbeView { ProbeView { self.counter } }
}

@MainActor
private struct ScopePage: Stage {
    typealias Content = ProbeView

    var scope: ServiceScope
    var duplicate = false
    var includeSecondary = false
    var make: () -> Counter = Counter.init

    func registerComponents(in registry: Registry) {
        registry.register(IMCounterComponent.self)
        registry.register(Second.self)
        registry.register(Secondary.self)
    }

    func autoRegister(in services: Services) {
        let counter = services.primaryCounter
        counter.register { make() }.scope(scope)
        if includeSecondary {
            services.secondaryCounter.register { make() }.scope(.cached)
        }
        if duplicate { counter.register { make() } }
    }

    static func components(in store: Store) -> [ComponentID]? {
        switch store.state(SelectionState.self).selection {
        case .first: [IMCounterComponent.id]
        case .second: [Second.id]
        case .both: [IMCounterComponent.id, Second.id]
        case .empty: []
        case .namedPair: [IMCounterComponent.id, Secondary.id]
        case .secondary: [Secondary.id]
        }
    }
}

@MainActor
struct ServiceScopeTests {
    @Test func componentIDsSupportInferredAndExplicitNames() {
        #expect(IMCounterComponent.id.rawValue == "im-counter")
        #expect(Secondary.id.rawValue == "alternative-counter")
    }

    @Test func unusedDependenciesStayLazy() throws {
        for scope in [ServiceScope.unique, .shared, .cached] {
            var creations = 0
            let runtime = try StageRuntime(ScopePage(scope: scope) {
                creations += 1
                return Counter()
            })
            try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .both }
            try runtime.enter(session: "b") { $0.state(SelectionState.self).selection = .empty }
            try runtime.close()
            #expect(creations == 0)
        }
    }

    @Test func uniqueBelongsToItsInjectionForOneBinding() throws {
        let runtime = try StageRuntime(ScopePage(scope: .unique))
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .both }
        let firstView = try #require(runtime.view(for: IMCounterComponent.id))
        let first = firstView.read()
        let second = try #require(runtime.view(for: Second.id)).read()
        #expect(first !== second)
        #expect(runtime.service((any Counting).self) == nil)
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .first }
        #expect(firstView.read() === first)
        #expect(first.stops == 0 && second.stops == 1)
        try runtime.enter(session: "b") { $0.state(SelectionState.self).selection = .first }
        #expect(runtime.view(for: IMCounterComponent.id) === firstView)
        let rebound = firstView.read()
        #expect(first.stops == 1 && rebound !== first)
        #expect(rebound.starts == ["b"])
        try runtime.close()
        #expect(rebound.stops == 1)
    }

    @Test func sharedTransfersBetweenLayoutsUntilLastConsumerLeaves() throws {
        let runtime = try StageRuntime(ScopePage(scope: .shared))
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .first }
        let first = try #require(runtime.view(for: IMCounterComponent.id)).read()
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .second }
        #expect(try #require(runtime.view(for: Second.id)).read() === first)
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .both }
        #expect(try #require(runtime.view(for: IMCounterComponent.id)).read() === first)
        #expect(first.starts == ["a"] && first.stops == 0)
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .empty }
        #expect(first.stops == 1)
        #expect(runtime.service((any Counting).self) == nil)
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .second }
        #expect(try #require(runtime.view(for: Second.id)).read() !== first)
    }

    @Test func cachedSurvivesLayoutGapsAndIsIsolatedPerRuntimeAndSession() throws {
        let runtime = try StageRuntime(ScopePage(scope: .cached))
        let adjacent = try StageRuntime(ScopePage(scope: .cached))
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .first }
        let first = try #require(runtime.view(for: IMCounterComponent.id)).read()
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .empty }
        #expect(runtime.service((any Counting).self) === first)
        try adjacent.enter(session: "a") { $0.state(SelectionState.self).selection = .empty }
        let other = try #require(adjacent.service((any Counting).self))
        #expect(other !== first)
        try runtime.enter(session: "b") { $0.state(SelectionState.self).selection = .first }
        #expect(first.stops == 1 && other.stops == 0)
        let rebound = try #require(runtime.service((any Counting).self))
        #expect(rebound !== first && rebound.starts == ["b"])
        try runtime.close()
        try runtime.close()
        #expect(rebound.stops == 1)
    }

    @Test func keyPathsDistinguishTwoEntriesWithTheSameProtocol() throws {
        let runtime = try StageRuntime(ScopePage(scope: .shared, includeSecondary: true))
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .namedPair }
        let first = try #require(runtime.view(for: IMCounterComponent.id)).read()
        let other = try #require(runtime.view(for: Secondary.id)).read()
        #expect(first !== other)
        #expect(runtime.service(\.primaryCounter) === first)
        #expect(runtime.service(\.secondaryCounter) === other)
        #expect(runtime.service((any Counting).self) == nil)

        #expect(throws: StageError.ambiguousService(component: Second.id, service: "Counting")) {
            try runtime.enter(session: "b") { $0.state(SelectionState.self).selection = .second }
        }
        #expect(runtime.session == "a")
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .empty }
        #expect(first.stops == 1 && other.stops == 0)
        #expect(runtime.service(\.primaryCounter) == nil)
        #expect(runtime.service(\.secondaryCounter) === other)
    }

    @Test func missingKeyPathDoesNotFallBackToSameProtocol() throws {
        let runtime = try StageRuntime(ScopePage(scope: .shared))
        try runtime.enter(session: "a") { $0.state(SelectionState.self).selection = .first }
        #expect(throws: StageError.missingService(component: Secondary.id, service: "secondaryCounter")) {
            try runtime.enter(session: "b") { $0.state(SelectionState.self).selection = .secondary }
        }
        #expect(runtime.session == "a")
        #expect(runtime.service(\.secondaryCounter) == nil)
    }

    @Test func duplicateProtocolRegistrationFails() {
        #expect(throws: StageError.duplicateService("primaryCounter")) {
            try StageRuntime(ScopePage(scope: .unique, duplicate: true))
        }
    }
}
