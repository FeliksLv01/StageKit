import StageKit
import Testing

private enum ScreenState {
    case empty, collapsed, expanded, moved, duplicate, missingDependency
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

    init() { History.events.append("main.init") }

    func bind(_ context: Context<ScreenState>) {
        #expect(context.service((any Playing).self) === playback)
        #expect(context.service(Conversation.self) != nil)
        #expect(context.service(MissingService.self) == nil)
        History.events.append("main.bind.\(context.session.rawValue)")
    }

    func update(_ state: ScreenState) { History.events.append("main.update") }
    func unbind() { History.events.append("main.unbind") }
    func makeView() -> TestView { TestView() }
}

@MainActor
@Component("guest", services: [(any Playing).self])
private final class GuestComponent {
    func bind(_ context: Context<ScreenState>) {
        #expect(context.service((any Playing).self) != nil)
        #expect(context.service(Conversation.self) == nil)
        History.events.append("guest.bind")
    }

    func unbind() { History.events.append("guest.unbind") }
    func makeView() -> TestView { TestView() }
}

@MainActor
@Component("missing", services: [MissingService.self])
private final class UnconfiguredComponent {
    typealias State = ScreenState
    func makeView() -> TestView { TestView() }
}

@MainActor
private struct TestPage: Stage {
    typealias Content = TestView
    typealias State = ScreenState

    func registerComponents(in registry: Registry) {
        registry.register(MainComponent.self)
        registry.register(GuestComponent.self)
        registry.register(UnconfiguredComponent.self)
    }

    func autoRegister(in services: Services) {
        services.service(Conversation.self).register { Conversation() }.scope(.cached)
        services.service((any Playing).self).register { Playback() }.scope(.shared)
    }

    @LayoutBuilder
    static func layout(for state: ScreenState) -> LayoutNode {
        switch state {
        case .empty:
            LayoutNode.empty
        case .collapsed, .expanded:
            VStack {
                MainComponent.node()
                if state == .expanded {
                    GuestComponent.node()
                }
            }
        case .moved:
            ZStack {
                MainComponent.node()
            }
        case .duplicate:
            VStack {
                for _ in 0..<2 {
                    MainComponent.node()
                }
            }
        case .missingDependency:
            UnconfiguredComponent.node()
        }
    }
}

@Suite(.serialized)
@MainActor
struct StageRuntimeTests {
    @Test
    func changesInLayoutReuseComponentsAndSharedServices() throws {
        History.events = []
        let runtime = try StageRuntime(TestPage())
        #expect(runtime.service((any Playing).self) == nil)

        try runtime.apply(.collapsed, session: "A")
        let playback = try #require(runtime.service((any Playing).self))
        #expect(History.events == ["main.init", "playback.start.A", "conversation.start.A", "main.bind.A"])

        History.events = []
        try runtime.apply(.expanded, session: "A")
        try runtime.apply(.moved, session: "A")
        #expect(runtime.service((any Playing).self) === playback)
        #expect(runtime.componentIDs == [MainComponent.id])
        #expect(History.events == ["main.update", "guest.bind", "guest.unbind", "main.update"])

        History.events = []
        try runtime.apply(.empty, session: "A")
        #expect(runtime.service((any Playing).self) == nil)
        #expect(runtime.service(Conversation.self) != nil)
        try runtime.close()
        #expect(runtime.service(Conversation.self) == nil)
        #expect(History.events == ["main.unbind", "playback.stop", "conversation.stop"])
    }

    @Test
    func switchingSessionsUnbindsBeforeStoppingServicesAndReusesComponent() throws {
        History.events = []
        let runtime = try StageRuntime(TestPage())
        try runtime.apply(.collapsed, session: "A")

        let initialView = try #require(runtime.view(for: MainComponent.self))
        let initialPlayback = try #require(runtime.service((any Playing).self))
        History.events = []
        try runtime.apply(.collapsed, session: "B")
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
    func typedNodeAndDynamicIDResolveTheSameMountedView() throws {
        let runtime = try StageRuntime(TestPage())
        try runtime.apply(.collapsed, session: "A")
        let native = MainComponent.node()
        let decoded = LayoutNode.component("main")
        let view = try #require(runtime.view(for: MainComponent.self))
        #expect(native == decoded)
        #expect(runtime.view(for: ComponentID("main")) === view)
        #expect(runtime.view(for: GuestComponent.self) == nil)
    }

    @Test
    func invalidConfigurationsLeaveCurrentSessionUntouched() throws {
        History.events = []
        let runtime = try StageRuntime(TestPage())
        try runtime.apply(.collapsed, session: "A")

        History.events = []
        #expect(throws: StageError.duplicatePlacement(MainComponent.id)) {
            try runtime.apply(.duplicate, session: "B")
        }
        #expect(throws: StageError.missingService(component: UnconfiguredComponent.id, service: "MissingService")) {
            try runtime.apply(.missingDependency, session: "B")
        }
        #expect(runtime.session == "A")
        #expect(runtime.componentIDs == [MainComponent.id])
        #expect(History.events.isEmpty)
        try runtime.close()
    }

    @Test
    func registryRegistrationSupportsNonMacroPagesAndDetectsDuplicates() throws {
        struct RegistryPage: Stage {
            typealias State = ScreenState
            typealias Content = TestView

            let duplicate: Bool

            func registerComponents(in registry: ComponentRegistry<ScreenState, TestView>) {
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

            @LayoutBuilder
            static func layout(for state: ScreenState) -> LayoutNode {
                VStack {
                    MainComponent.node()
                    if state == .expanded {
                        GuestComponent.node()
                    }
                }
            }
        }

        let runtime = try StageRuntime(RegistryPage(duplicate: false))
        try runtime.apply(.expanded, session: "A")
        #expect(runtime.view(for: MainComponent.self) != nil)
        #expect(runtime.view(for: GuestComponent.self) != nil)
        try runtime.close()

        #expect(throws: StageError.duplicateComponent(MainComponent.id)) {
            _ = try StageRuntime(RegistryPage(duplicate: true))
        }
    }
}
