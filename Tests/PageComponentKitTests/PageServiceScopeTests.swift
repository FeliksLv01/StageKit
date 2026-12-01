import PageComponentKit
import Testing

@MainActor
private protocol Counting: AnyObject {
    var starts: [PageSessionID] { get }
    var stops: Int { get }
}

private final class Counter: Counting, PageService {
    var starts: [PageSessionID] = []
    var stops = 0

    func start(in session: PageSessionID) { starts.append(session) }
    func stop() { stops += 1 }
}

@MainActor
private final class ProbeView {
    let read: () -> any Counting
    init(read: @escaping () -> any Counting) { self.read = read }
}

private enum Selection { case first, second, both, empty, namedPair, secondary }

private extension PageServices {
    var primaryCounter: PageServiceEntry<any Counting> { service() }
    var secondaryCounter: PageServiceEntry<any Counting> { service() }
}

@MainActor
@PageComponent
private final class IMCounterComponent {
    typealias State = Selection
    @PageInjected(\.primaryCounter) private var counter
    func makeView() -> ProbeView { ProbeView { self.counter } }
}

@MainActor
@PageComponent("second")
private final class Second {
    typealias State = Selection
    @PageInjected private var counter: any Counting
    func makeView() -> ProbeView { ProbeView { self.counter } }
}

@MainActor
@PageComponent("alternative-counter")
private final class Secondary {
    @PageInjected(\.secondaryCounter) private var counter

    func bind(_ context: PageContext<Selection>) {
        #expect(context.service(\.secondaryCounter) === counter)
        #expect(context.service(\.primaryCounter) == nil)
    }

    func makeView() -> ProbeView { ProbeView { self.counter } }
}

@MainActor
private struct ScopePage: PageDefinition {
    typealias State = Selection
    typealias Content = ProbeView

    var scope: PageServiceScope
    var duplicate = false
    var includeSecondary = false
    var make: () -> Counter = Counter.init

    func registerComponents(in registry: Registry) {
        registry.register(IMCounterComponent.self)
        registry.register(Second.self)
        registry.register(Secondary.self)
    }

    func autoRegister(in services: PageServices) {
        let counter = services.primaryCounter
        counter.register { make() }.scope(scope)
        if includeSecondary {
            services.secondaryCounter.register { make() }.scope(.cached)
        }
        if duplicate { counter.register { make() } }
    }

    static func layout(for state: Selection) -> PageLayoutNode {
        switch state {
        case .first: IMCounterComponent.node()
        case .second: Second.node()
        case .both: PageVStack { IMCounterComponent.node(); Second.node() }
        case .empty: .empty
        case .namedPair: PageVStack { IMCounterComponent.node(); Secondary.node() }
        case .secondary: Secondary.node()
        }
    }
}

@MainActor
struct PageServiceScopeTests {
    @Test func componentIDsSupportInferredAndExplicitNames() {
        #expect(IMCounterComponent.id.rawValue == "im-counter")
        #expect(Secondary.id.rawValue == "alternative-counter")
    }

    @Test func unusedDependenciesStayLazy() throws {
        for scope in [PageServiceScope.unique, .shared, .cached] {
            var creations = 0
            let runtime = try PageRuntime(ScopePage(scope: scope) {
                creations += 1
                return Counter()
            })
            try runtime.apply(.both, session: "a")
            try runtime.apply(.empty, session: "b")
            try runtime.close()
            #expect(creations == 0)
        }
    }

    @Test func uniqueBelongsToItsInjectionForOneBinding() throws {
        let runtime = try PageRuntime(ScopePage(scope: .unique))
        try runtime.apply(.both, session: "a")
        let firstView = try #require(runtime.view(for: IMCounterComponent.id))
        let first = firstView.read()
        let second = try #require(runtime.view(for: Second.id)).read()
        #expect(first !== second)
        #expect(runtime.service((any Counting).self) == nil)
        try runtime.apply(.first, session: "a")
        #expect(firstView.read() === first)
        #expect(first.stops == 0 && second.stops == 1)
        try runtime.apply(.first, session: "b")
        #expect(runtime.view(for: IMCounterComponent.id) === firstView)
        let rebound = firstView.read()
        #expect(first.stops == 1 && rebound !== first)
        #expect(rebound.starts == ["b"])
        try runtime.close()
        #expect(rebound.stops == 1)
    }

    @Test func sharedTransfersBetweenLayoutsUntilLastConsumerLeaves() throws {
        let runtime = try PageRuntime(ScopePage(scope: .shared))
        try runtime.apply(.first, session: "a")
        let first = try #require(runtime.view(for: IMCounterComponent.id)).read()
        try runtime.apply(.second, session: "a")
        #expect(try #require(runtime.view(for: Second.id)).read() === first)
        try runtime.apply(.both, session: "a")
        #expect(try #require(runtime.view(for: IMCounterComponent.id)).read() === first)
        #expect(first.starts == ["a"] && first.stops == 0)
        try runtime.apply(.empty, session: "a")
        #expect(first.stops == 1)
        #expect(runtime.service((any Counting).self) == nil)
        try runtime.apply(.second, session: "a")
        #expect(try #require(runtime.view(for: Second.id)).read() !== first)
    }

    @Test func cachedSurvivesLayoutGapsAndIsIsolatedPerRuntimeAndSession() throws {
        let runtime = try PageRuntime(ScopePage(scope: .cached))
        let adjacent = try PageRuntime(ScopePage(scope: .cached))
        try runtime.apply(.first, session: "a")
        let first = try #require(runtime.view(for: IMCounterComponent.id)).read()
        try runtime.apply(.empty, session: "a")
        #expect(runtime.service((any Counting).self) === first)
        try adjacent.apply(.empty, session: "a")
        let other = try #require(adjacent.service((any Counting).self))
        #expect(other !== first)
        try runtime.apply(.first, session: "b")
        #expect(first.stops == 1 && other.stops == 0)
        let rebound = try #require(runtime.service((any Counting).self))
        #expect(rebound !== first && rebound.starts == ["b"])
        try runtime.close()
        try runtime.close()
        #expect(rebound.stops == 1)
    }

    @Test func keyPathsDistinguishTwoEntriesWithTheSameProtocol() throws {
        let runtime = try PageRuntime(ScopePage(scope: .shared, includeSecondary: true))
        try runtime.apply(.namedPair, session: "a")
        let first = try #require(runtime.view(for: IMCounterComponent.id)).read()
        let other = try #require(runtime.view(for: Secondary.id)).read()
        #expect(first !== other)
        #expect(runtime.service(\.primaryCounter) === first)
        #expect(runtime.service(\.secondaryCounter) === other)
        #expect(runtime.service((any Counting).self) == nil)

        #expect(throws: PageConfigurationError.ambiguousService(component: Second.id, service: "Counting")) {
            try runtime.apply(.second, session: "b")
        }
        #expect(runtime.session == "a")
        try runtime.apply(.empty, session: "a")
        #expect(first.stops == 1 && other.stops == 0)
        #expect(runtime.service(\.primaryCounter) == nil)
        #expect(runtime.service(\.secondaryCounter) === other)
    }

    @Test func missingKeyPathDoesNotFallBackToSameProtocol() throws {
        let runtime = try PageRuntime(ScopePage(scope: .shared))
        try runtime.apply(.first, session: "a")
        #expect(throws: PageConfigurationError.missingService(component: Secondary.id, service: "secondaryCounter")) {
            try runtime.apply(.secondary, session: "b")
        }
        #expect(runtime.session == "a")
        #expect(runtime.service(\.secondaryCounter) == nil)
    }

    @Test func duplicateProtocolRegistrationFails() {
        #expect(throws: PageConfigurationError.duplicateService("primaryCounter")) {
            try PageRuntime(ScopePage(scope: .unique, duplicate: true))
        }
    }
}
