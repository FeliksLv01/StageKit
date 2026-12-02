import Combine
import StageKit
import Testing

private enum ScreenMode {
    case empty, collapsed, expanded, moved, duplicate, missingDependency
}

@MainActor
private final class ScreenState: StageState {
    @Published var screenMode: ScreenMode = .empty
}

private final class TestView {}

@MainActor
private enum History {
    static var events: [String] = []
}

@MainActor
private protocol Playing: AnyObject {}

private final class Playback: Service, Playing {
    func start(in session: SessionID) { History.events.append("playback.start.\(session.rawValue)") }
    func stop() { History.events.append("playback.stop") }
}

private final class Conversation: Service {
    func start(in session: SessionID) { History.events.append("conversation.start.\(session.rawValue)") }
    func stop() { History.events.append("conversation.stop") }
}

private final class MissingService: Service {
    func start(in session: SessionID) {}
    func stop() {}
}

@MainActor
@Component(services: [Conversation.self])
private final class MainComponent {
    @Injected private var playback: any Playing
    private var cancellables: Set<AnyCancellable> = []

    init() { History.events.append("main.init") }

    func bind(_ context: Context) {
        #expect(context.service((any Playing).self) === playback)
        #expect(context.service(Conversation.self) != nil)
        #expect(context.service(MissingService.self) == nil)
        History.events.append("main.bind.\(context.session.rawValue)")
        context.store.state(ScreenState.self).$screenMode.dropFirst().sink { _ in
            History.events.append("main.modeChanged")
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
        History.events.append("main.unbind")
    }

    var view: TestView { TestView() }
}

@MainActor
@Component("guest", services: [(any Playing).self])
private final class GuestComponent {
    func bind(_ context: Context) {
        #expect(context.service((any Playing).self) != nil)
        #expect(context.service(Conversation.self) == nil)
        History.events.append("guest.bind")
    }

    func unbind() { History.events.append("guest.unbind") }
    var view: TestView { TestView() }
}

@MainActor
@Component("missing", services: [MissingService.self])
private final class UnconfiguredComponent {
    var view: TestView { TestView() }
}

@MainActor
private struct TestPage: Stage {
    typealias Content = TestView

    func registerComponents(in registry: Registry) {
        registry.register(MainComponent.self)
        registry.register(GuestComponent.self)
        registry.register(UnconfiguredComponent.self)
    }

    func autoRegister(in services: Services) {
        services.service(Conversation.self).register { Conversation() }.scope(.cached)
        services.service((any Playing).self).register { Playback() }.scope(.shared)
    }

    @ComponentListBuilder
    static func components(in store: Store) -> [ComponentID]? {
        switch store.state(ScreenState.self).screenMode {
        case .empty:
            []
        case .collapsed, .expanded:
            MainComponent.id
            if store.state(ScreenState.self).screenMode == .expanded {
                GuestComponent.id
            }
        case .moved:
            MainComponent.id
        case .duplicate:
            for _ in 0..<2 {
                MainComponent.id
            }
        case .missingDependency:
            UnconfiguredComponent.id
        }
    }
}

@Suite(.serialized)
@MainActor
struct StageRuntimeTests {
    @Test
    func changesInComponentsReuseInstancesAndSharedServices() throws {
        History.events = []
        let runtime = try StageRuntime(TestPage())
        #expect(runtime.service((any Playing).self) == nil)

        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .collapsed }
        let playback = try #require(runtime.service((any Playing).self))
        #expect(History.events == ["main.init", "playback.start.A", "conversation.start.A", "main.bind.A"])

        History.events = []
        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .expanded }
        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .moved }
        #expect(runtime.service((any Playing).self) === playback)
        #expect(runtime.componentIDs == [MainComponent.id])
        #expect(History.events == ["main.modeChanged", "guest.bind", "main.modeChanged", "guest.unbind"])

        History.events = []
        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .empty }
        #expect(runtime.service((any Playing).self) == nil)
        #expect(runtime.service(Conversation.self) != nil)
        try runtime.close()
        #expect(runtime.service(Conversation.self) == nil)
        #expect(History.events == ["main.modeChanged", "main.unbind", "playback.stop", "conversation.stop"])
    }

    @Test
    func switchingSessionsUnbindsBeforeStoppingServicesAndReusesComponent() throws {
        History.events = []
        let runtime = try StageRuntime(TestPage())
        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .collapsed }

        let initialView = try #require(runtime.view(for: MainComponent.self))
        let initialPlayback = try #require(runtime.service((any Playing).self))
        History.events = []
        try runtime.enter(session: "B") { $0.state(ScreenState.self).screenMode = .collapsed }
        #expect(runtime.view(for: MainComponent.self) === initialView)
        #expect(runtime.service((any Playing).self) !== initialPlayback)
        #expect(runtime.session == "B")
        #expect(History.events == [
            "main.unbind", "playback.stop", "conversation.stop",
            "playback.start.B", "conversation.start.B", "main.bind.B",
        ])

        History.events = []
        try runtime.close()
        try runtime.close()
        #expect(runtime.session == nil)
        #expect(History.events == ["main.unbind", "playback.stop", "conversation.stop"])
    }

    @Test
    func typedComponentAndDynamicIDResolveTheSameMountedView() throws {
        let runtime = try StageRuntime(TestPage())
        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .collapsed }
        let view = try #require(runtime.view(for: MainComponent.self))
        #expect(MainComponent.id == ComponentID("main"))
        #expect(runtime.view(for: ComponentID("main")) === view)
        #expect(runtime.view(for: GuestComponent.self) == nil)
    }

    @Test
    func invalidConfigurationsLeaveCurrentSessionUntouched() throws {
        History.events = []
        let runtime = try StageRuntime(TestPage())
        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .collapsed }

        History.events = []
        let original = runtime.store.state(ScreenState.self)
        #expect(throws: StageError.duplicatePlacement(MainComponent.id)) {
            try runtime.enter(session: "B") { $0.state(ScreenState.self).screenMode = .duplicate }
        }
        #expect(throws: StageError.missingService(component: UnconfiguredComponent.id, service: "MissingService")) {
            try runtime.enter(session: "B") { $0.state(ScreenState.self).screenMode = .missingDependency }
        }
        #expect(runtime.store.state(ScreenState.self) === original)
        #expect(original.screenMode == .collapsed)
        #expect(runtime.session == "A")
        #expect(runtime.componentIDs == [MainComponent.id])
        #expect(History.events.isEmpty)
        try runtime.close()
    }

    @Test
    func registryRegistrationDetectsDuplicates() throws {
        struct RegistryPage: Stage {
            typealias Content = TestView
            let duplicate: Bool

            func registerComponents(in registry: Registry) {
                registry.register(MainComponent.self)
                registry.register(GuestComponent.self)
                if duplicate {
                    registry.register(MainComponent.self)
                }
            }

            func autoRegister(in services: Services) {
                services.service(Conversation.self).register { Conversation() }.scope(.cached)
                services.service((any Playing).self).register { Playback() }.scope(.shared)
            }

            @ComponentListBuilder
            static func components(in store: Store) -> [ComponentID]? {
                MainComponent.id
                if store.state(ScreenState.self).screenMode == .expanded {
                    GuestComponent.id
                }
            }
        }

        let runtime = try StageRuntime(RegistryPage(duplicate: false))
        try runtime.enter(session: "A") { $0.state(ScreenState.self).screenMode = .expanded }
        #expect(runtime.view(for: MainComponent.self) != nil)
        #expect(runtime.view(for: GuestComponent.self) != nil)
        try runtime.close()

        #expect(throws: StageError.duplicateComponent(MainComponent.id)) {
            _ = try StageRuntime(RegistryPage(duplicate: true))
        }
    }
}
