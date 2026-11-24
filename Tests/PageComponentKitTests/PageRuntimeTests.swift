import PageComponentKit
import Testing

private enum ScreenState {
    case empty, collapsed, expanded, moved, duplicate, missingDependency
}

private final class TestView {}

private enum Region {
    case main, overlay
}

@MainActor
private enum History {
    static var events: [String] = []
}

@MainActor
private protocol Playing: AnyObject {}

private final class Playback: PageService, Playing {
    func start(in session: PageSessionID) { History.events.append("playback.start.\(session.rawValue)") }
    func stop() { History.events.append("playback.stop") }
}

private final class Conversation: PageService {
    func start(in session: PageSessionID) { History.events.append("conversation.start.\(session.rawValue)") }
    func stop() { History.events.append("conversation.stop") }
}

private final class MissingService: PageService {
    func start(in session: PageSessionID) {}
    func stop() {}
}

@MainActor
@PageComponent(services: [Conversation.self])
private final class MainComponent {
    @PageInjected private var playback: any Playing

    init() { History.events.append("main.init") }

    func bind(_ context: PageContext<ScreenState>) {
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
@PageComponent("guest", services: [(any Playing).self])
private final class GuestComponent {
    func bind(_ context: PageContext<ScreenState>) {
        #expect(context.service((any Playing).self) != nil)
        #expect(context.service(Conversation.self) == nil)
        History.events.append("guest.bind")
    }

    func unbind() { History.events.append("guest.unbind") }
    func makeView() -> TestView { TestView() }
}

@MainActor
@PageComponent("missing", services: [MissingService.self])
private final class UnconfiguredComponent {
    typealias State = ScreenState
    func makeView() -> TestView { TestView() }
}

@MainActor
@PageManifest(MainComponent.self, GuestComponent.self, UnconfiguredComponent.self)
private struct TestPage {
    typealias Content = TestView
    typealias State = ScreenState

    func autoRegister(in services: PageServices) {
        services.service(Conversation.self).register { Conversation() }.scope(.cached)
        services.service((any Playing).self).register { Playback() }.scope(.shared)
    }

    @PageLayoutBuilder<Region>
    static func layout(for state: ScreenState) -> [PagePlacement<Region>] {
        switch state {
        case .empty:
            []
        case .collapsed, .expanded:
            MainComponent.place(in: .main)
            if state == .expanded {
                GuestComponent.place(in: .overlay)
            }
        case .moved:
            MainComponent.place(in: .overlay)
        case .duplicate:
            for region in [Region.main, .overlay] {
                MainComponent.place(in: region)
            }
        case .missingDependency:
            UnconfiguredComponent.place(in: .main)
        }
    }
}

@Suite(.serialized)
@MainActor
struct PageRuntimeTests {
    @Test
    func changesInLayoutReuseComponentsAndSharedServices() throws {
        History.events = []
        let runtime = try PageRuntime(TestPage())
        #expect(runtime.service((any Playing).self) == nil)

        try runtime.apply(.collapsed, session: "A")
        let playback = try #require(runtime.service((any Playing).self))
        #expect(History.events == ["main.init", "playback.start.A", "conversation.start.A", "main.bind.A"])

        History.events = []
        try runtime.apply(.expanded, session: "A")
        try runtime.apply(.moved, session: "A")
        #expect(runtime.service((any Playing).self) === playback)
        #expect(runtime.placements == [.init(MainComponent.self, in: .overlay)])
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
        let runtime = try PageRuntime(TestPage())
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
    func staticPlacementAndDynamicIDResolveTheSameMountedView() throws {
        let runtime = try PageRuntime(TestPage())
        try runtime.apply(.collapsed, session: "A")
        let native = PagePlacement(MainComponent.self, in: Region.main)
        let decoded = PagePlacement(PageComponentID("main"), in: Region.main)
        let view = try #require(runtime.view(for: MainComponent.self))
        #expect(native == decoded)
        #expect(runtime.view(for: decoded) === view)
        #expect(runtime.view(for: GuestComponent.self) == nil)
    }

    @Test
    func invalidConfigurationsLeaveCurrentSessionUntouched() throws {
        History.events = []
        let runtime = try PageRuntime(TestPage())
        try runtime.apply(.collapsed, session: "A")

        History.events = []
        #expect(throws: PageConfigurationError.duplicatePlacement(MainComponent.id)) {
            try runtime.apply(.duplicate, session: "B")
        }
        #expect(throws: PageConfigurationError.missingService(component: UnconfiguredComponent.id, service: "MissingService")) {
            try runtime.apply(.missingDependency, session: "B")
        }
        #expect(runtime.session == "A")
        #expect(runtime.placements == [.init(MainComponent.self, in: .main)])
        #expect(History.events.isEmpty)
        try runtime.close()
    }

    @Test
    func registryRegistrationSupportsNonMacroPagesAndDetectsDuplicates() throws {
        struct RegistryPage: PageDefinition {
            typealias State = ScreenState
            typealias Region = PageRuntimeTestsRegion
            typealias Content = TestView

            let duplicate: Bool

            func registerComponents(in registry: PageComponentRegistry<ScreenState, TestView>) {
                registry.register(MainComponent.self)
                registry.register(GuestComponent.self)
                if duplicate {
                    registry.register(MainComponent.self)
                }
            }

            func autoRegister(in services: PageServices) {
                services.service(Conversation.self).register { Conversation() }.scope(.cached)
                services.service((any Playing).self).register { Playback() }.scope(.shared)
            }

            @PageLayoutBuilder<PageRuntimeTestsRegion>
            static func layout(for state: ScreenState) -> [PagePlacement<PageRuntimeTestsRegion>] {
                MainComponent.place(in: .main)
                if state == .expanded {
                    GuestComponent.place(in: .overlay)
                }
            }
        }

        let runtime = try PageRuntime(RegistryPage(duplicate: false))
        try runtime.apply(.expanded, session: "A")
        #expect(runtime.view(for: MainComponent.self) != nil)
        #expect(runtime.view(for: GuestComponent.self) != nil)
        try runtime.close()

        #expect(throws: PageConfigurationError.duplicateComponent(MainComponent.id)) {
            _ = try PageRuntime(RegistryPage(duplicate: true))
        }
    }
}

private enum PageRuntimeTestsRegion: Hashable {
    case main, overlay
}
