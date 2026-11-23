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

private final class Playback: PageService {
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
@PageComponent("main", services: [Playback.self, Conversation.self])
private final class MainComponent {

    init() { History.events.append("main.init") }

    func bind(_ context: PageContext<ScreenState>) {
        #expect(context.service(Playback.self) != nil)
        #expect(context.service(Conversation.self) != nil)
        #expect(context.service(MissingService.self) == nil)
        History.events.append("main.bind.\(context.session.rawValue)")
    }

    func update(_ state: ScreenState) { History.events.append("main.update") }
    func unbind() { History.events.append("main.unbind") }
    func makeView() -> TestView { TestView() }
}

@MainActor
@PageComponent("guest", services: [Playback.self])
private final class GuestComponent {
    func bind(_ context: PageContext<ScreenState>) {
        #expect(context.service(Playback.self) != nil)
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
private enum TestPage {
    typealias Content = TestView
    typealias State = ScreenState

    static let services: [PageServiceRegistration] = [
        .init(Conversation.self, lifetime: .session) { Conversation() },
        .init(Playback.self) { Playback() },
    ]

    static func layout(for state: ScreenState) -> [PagePlacement<Region>] {
        switch state {
        case .empty: []
        case .collapsed: [.init(MainComponent.id, in: .main)]
        case .expanded: [.init(MainComponent.id, in: .main), .init(GuestComponent.id, in: .overlay)]
        case .moved: [.init(MainComponent.id, in: .overlay)]
        case .duplicate: [.init(MainComponent.id, in: .main), .init(MainComponent.id, in: .overlay)]
        case .missingDependency: [.init(UnconfiguredComponent.id, in: .main)]
        }
    }
}

@Suite(.serialized)
@MainActor
struct PageRuntimeTests {
    @Test
    func changesInLayoutReuseComponentsAndSharedServices() throws {
        History.events = []
        let runtime = try PageRuntime<TestPage>()
        #expect(runtime.service(Playback.self) == nil)

        try runtime.apply(.collapsed, session: "A")
        let playback = try #require(runtime.service(Playback.self))
        #expect(History.events == ["conversation.start.A", "playback.start.A", "main.init", "main.bind.A"])

        History.events = []
        try runtime.apply(.expanded, session: "A")
        try runtime.apply(.moved, session: "A")
        #expect(runtime.service(Playback.self) === playback)
        #expect(runtime.placements == [.init(MainComponent.id, in: .overlay)])
        #expect(History.events == ["main.update", "guest.bind", "guest.unbind", "main.update"])

        History.events = []
        try runtime.apply(.empty, session: "A")
        #expect(runtime.service(Playback.self) == nil)
        #expect(runtime.service(Conversation.self) != nil)
        try runtime.close()
        #expect(runtime.service(Conversation.self) == nil)
        #expect(History.events == ["main.unbind", "playback.stop", "conversation.stop"])
    }

    @Test
    func switchingSessionsUnbindsBeforeStoppingServicesAndReusesComponent() throws {
        History.events = []
        let runtime = try PageRuntime<TestPage>()
        try runtime.apply(.collapsed, session: "A")

        let initialView = try #require(runtime.view(for: MainComponent.id))
        let initialPlayback = try #require(runtime.service(Playback.self))
        History.events = []
        try runtime.apply(.collapsed, session: "B")
        #expect(runtime.view(for: MainComponent.id) === initialView)
        #expect(runtime.service(Playback.self) !== initialPlayback)
        #expect(runtime.session == "B")
        #expect(History.events == [
            "main.unbind", "playback.stop", "conversation.stop",
            "conversation.start.B", "playback.start.B", "main.bind.B",
        ])

        History.events = []
        try runtime.close()
        try runtime.close()
        #expect(runtime.session == nil)
        #expect(History.events == ["main.unbind", "playback.stop", "conversation.stop"])
    }

    @Test
    func invalidConfigurationsLeaveCurrentSessionUntouched() throws {
        History.events = []
        let runtime = try PageRuntime<TestPage>()
        try runtime.apply(.collapsed, session: "A")

        History.events = []
        #expect(throws: PageConfigurationError.duplicatePlacement(MainComponent.id)) {
            try runtime.apply(.duplicate, session: "B")
        }
        #expect(throws: PageConfigurationError.missingService(component: UnconfiguredComponent.id, service: "MissingService")) {
            try runtime.apply(.missingDependency, session: "B")
        }
        #expect(runtime.session == "A")
        #expect(runtime.placements == [.init(MainComponent.id, in: .main)])
        #expect(History.events.isEmpty)
        try runtime.close()
    }
}
