import Combine
import StageKit
import Testing

@MainActor
private final class FeatureState: StageState {
    @Published var showOptionalComponent = false
    var useExplicitOverride = false
    @Published var quickNote: String?
}

@MainActor
private protocol AudioSource: AnyObject {
    var streamName: String { get }
}

@MainActor
private protocol BroadcastListener: AnyObject {
    func didReceivePing(_ value: String)
}

@MainActor
private protocol BaseServiceProtocol: AnyObject {
    var tag: String { get }
}

@MainActor
private protocol DependentServiceProtocol: AnyObject {
    var resolvedTag: String? { get }
}

@MainActor
private protocol OptionalFeatureProtocol: AnyObject {
    var enabled: Bool { get }
}

private final class BaseService: BaseServiceProtocol, Service {
    let tag: String
    var stops = 0

    init(tag: String) { self.tag = tag }
    func start(in session: SessionID) {}
    func stop() { stops += 1 }
}

private final class DependentService: DependentServiceProtocol {
    let resolvedTag: String?

    init(base: (any BaseServiceProtocol)?) {
        resolvedTag = base?.tag
    }
}

private final class OptionalFeatureService: OptionalFeatureProtocol {
    let enabled = true
}

private extension Services {
    var baseService: ServiceEntry<any BaseServiceProtocol> { service() }
    var dependentService: ServiceEntry<any DependentServiceProtocol> { service() }
    var optionalFeature: ServiceEntry<any OptionalFeatureProtocol> { service() }
}

private struct MuteEvent { let muted: Bool }

private final class DummyView {}
private final class CustomState {}

@MainActor
@Component
private final class AudioComponent: AudioSource, BroadcastListener {
    @StoreState var chat: FeatureState
    @StageKit.StoreState var custom: CustomState?
    @Injected(\.dependentService) private var dependent
    @Injected(\.optionalFeature) private var optionalFeature: (any OptionalFeatureProtocol)?
    @Injected private var optionalByType: (any OptionalFeatureProtocol)?

    let streamName = "hls://room"
    var notes: [String] = []
    var mutedEvents: [Bool] = []
    var receivedPings: [String] = []
    var visibilities: [Visibility] = []
    private var cancellables: Set<AnyCancellable> = []

    func bind(_ context: Context) {
        #expect(dependent.resolvedTag == "base")
        chat.$quickNote.compactMap { $0 }.sink { [weak self] note in
            self?.notes.append(note)
        }.store(in: &cancellables)
        context.store.subscribe(to: MuteEvent.self) { [weak self] event in
            self?.mutedEvents.append(event.muted)
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
    }

    func visibilityDidChange(_ visibility: Visibility) {
        visibilities.append(visibility)
    }

    func didReceivePing(_ value: String) {
        receivedPings.append(value)
    }

    var hasOptionalFeature: Bool { optionalFeature?.enabled == true && optionalByType?.enabled == true }

    var view: DummyView { DummyView() }
}

@MainActor
@Component
private final class OverlayPeerComponent: BroadcastListener {
    static var initCount = 0

    var discoveredStreamName: String?
    var receivedPings: [String] = []

    init() {
        Self.initCount += 1
    }

    static func isActive(in store: Store) -> Bool {
        store.state(FeatureState.self).showOptionalComponent
    }

    func bind(_ context: Context) {
        context.store.state(FeatureState.self).quickNote = "overlay bound"
        discoveredStreamName = context.component(conformingTo: (any AudioSource).self)?.streamName
    }

    func didReceivePing(_ value: String) {
        receivedPings.append(value)
    }

    var view: DummyView { DummyView() }
}

@MainActor
private struct ArchPage: Stage {
    typealias Content = DummyView

    var registerOptional = false
    var baseInstance: BaseService

    func registerComponents(in registry: Registry) {
        registry.register(AudioComponent.self)
        registry.register(OverlayPeerComponent.self)
    }

    func autoRegister(in services: Services) {
        services.baseService.register { baseInstance }.scope(.runtime)
        services.dependentService.register { resolver in
            DependentService(base: resolver.service(\.baseService))
        }.scope(.shared)
        if registerOptional {
            services.optionalFeature.register { OptionalFeatureService() }.scope(.shared)
        }
    }

    static func components(in store: Store) -> [ComponentID]? {
        store.state(FeatureState.self).useExplicitOverride ? [AudioComponent.id] : nil
    }
}

@Suite(.serialized)
@MainActor
struct StageArchitectureTests {
    @Test func lazySlicesAndCustomInstances() {
        let store = Store()
        #expect(store.existing(FeatureState.self) == nil)
        let state: FeatureState = store.state()
        #expect(state === store.state(FeatureState.self))
        let replacement = FeatureState()
        store.set(replacement)
        #expect(store.state(FeatureState.self) === replacement)

        let custom = BaseService(tag: "custom")
        store.set(custom)
        #expect(store.existing(BaseService.self) === custom)
        store.remove(BaseService.self)
        #expect(store.existing(BaseService.self) == nil)
        #expect(store.state(FeatureState.self) === replacement)
    }

    @Test func storeStateRebindsPublishedStateAndReleasesSessionSlices() throws {
        let runtime = try StageRuntime(ArchPage(baseInstance: BaseService(tag: "base")))
        try runtime.enter(session: "A")
        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        weak var previousSlice = audio.chat
        runtime.store.state(FeatureState.self).quickNote = "A"
        #expect(audio.notes == ["A"])

        try runtime.enter(session: "B") { $0.state(FeatureState.self).quickNote = "B" }
        #expect(runtime.component(conformingTo: AudioComponent.self) === audio)
        #expect(previousSlice == nil)
        #expect(audio.chat === runtime.store.state(FeatureState.self))
        #expect(audio.notes == ["A", "B"])

        previousSlice = audio.chat
        try runtime.close()
        #expect(previousSlice == nil)
    }

    @Test func optionalStoreStateTracksInstalledInstanceAndUnbinds() throws {
        let runtime = try StageRuntime(ArchPage(baseInstance: BaseService(tag: "base")))
        try runtime.enter(session: "A")
        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        #expect(audio.custom == nil)
        let custom = CustomState()
        runtime.store.set(custom)
        #expect(audio.custom === custom)
        runtime.store.remove(CustomState.self)
        #expect(audio.custom == nil)
        try runtime.close()
        runtime.store.set(custom)
        #expect(audio.custom == nil)
    }

    @Test func preparedSlicesAndEventSubscriptionsAcrossSessions() throws {
        let runtime = try StageRuntime(ArchPage(baseInstance: BaseService(tag: "base")))
        var events: [String] = []
        let subscription = runtime.store.publisher(for: String.self).sink { events.append($0) }
        try runtime.enter(session: "A")
        let first = runtime.store.state(FeatureState.self)
        first.quickNote = "old"
        runtime.store.emit("first")
        var lateEvents: [String] = []
        let late = runtime.store.subscribe(to: String.self) { lateEvents.append($0) }

        var prepared: [FeatureState] = []
        try runtime.enter(session: "B") { prepared.append($0.state(FeatureState.self)) }
        let second = runtime.store.state(FeatureState.self)
        #expect(prepared.count == 1)
        #expect(prepared.first === second)
        #expect(first !== second)
        #expect(second.quickNote == nil)
        runtime.store.emit(42)
        runtime.store.emit("second")
        subscription.cancel()
        late.cancel()
        #expect(events == ["first", "second"])
        #expect(lateEvents == ["second"])
        try runtime.close()
        #expect(runtime.store.existing(FeatureState.self) == nil)
        #expect(runtime.store.state(FeatureState.self) !== second)
    }

    @Test func storeReloadRuntimeScopeServiceDIAndProtocolLookupWorkTogether() throws {
        OverlayPeerComponent.initCount = 0
        let base = BaseService(tag: "base")
        let runtime = try StageRuntime(ArchPage(registerOptional: false, baseInstance: base))

        try runtime.enter(session: "room-A") { $0.state(FeatureState.self).showOptionalComponent = false }
        #expect(runtime.componentIDs == [AudioComponent.id])
        #expect(OverlayPeerComponent.initCount == 0)

        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        #expect(audio.hasOptionalFeature == false)

        // Combine Store messaging works between host and components without calling enter/reload.
        runtime.store.emit(MuteEvent(muted: true))
        #expect(audio.mutedEvents == [true])

        // Enabling optional component and calling reload activates OverlayPeerComponent without rebinding AudioComponent.
        runtime.store.state(FeatureState.self).showOptionalComponent = true
        try runtime.reload()
        #expect(runtime.componentIDs == [AudioComponent.id, OverlayPeerComponent.id])
        let peer = try #require(runtime.component(conformingTo: OverlayPeerComponent.self))
        #expect(audio.notes == ["overlay bound"])
        runtime.store.state(FeatureState.self).showOptionalComponent = false
        #expect(audio.notes == ["overlay bound"])
        #expect(peer.discoveredStreamName == "hls://room")

        // Protocol broadcast hits all conforming active components.
        for listener in runtime.components(conformingTo: (any BroadcastListener).self) {
            listener.didReceivePing("hello")
        }
        #expect(audio.receivedPings == ["hello"])
        #expect(peer.receivedPings == ["hello"])

        // Switching sessions preserves .runtime scoped service and clears store cache.
        runtime.store.state(FeatureState.self).quickNote = "room-A-note"
        try runtime.enter(session: "room-B") { $0.state(FeatureState.self).showOptionalComponent = true }
        #expect(base.stops == 0)
        #expect(runtime.store.state(FeatureState.self).quickNote == "overlay bound")

        // Explicit selector overrides self-declarations.
        runtime.store.state(FeatureState.self).useExplicitOverride = true
        try runtime.reload()
        #expect(runtime.componentIDs == [AudioComponent.id])

        // Closing stops .runtime services too.
        try runtime.close()
        #expect(base.stops == 1)
    }

    @Test func optionalInjectedResolvesWhenRegistered() throws {
        let runtime = try StageRuntime(ArchPage(registerOptional: true, baseInstance: BaseService(tag: "base")))
        try runtime.enter(session: "room-A")
        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        #expect(audio.hasOptionalFeature == true)
        try runtime.close()
    }

    @Test func feedVisibilityForwardsToActiveComponents() throws {
        let runtime = try StageRuntime(ArchPage(registerOptional: false, baseInstance: BaseService(tag: "base")))
        try runtime.enter(session: "room-A")
        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))

        runtime.setVisibility(.willCenter)
        runtime.setVisibility(.centered)
        runtime.setVisibility(.centered)
        runtime.setVisibility(.offScreen)

        #expect(audio.visibilities == [.willCenter, .centered, .offScreen])
        try runtime.close()
    }

    @Test func handoffPoolTransfersResourceAndExpiresUntakenOnes() async throws {
        final class PlayerToken {
            var stopped = false
        }

        let pool = HandoffPool()
        let takenToken = PlayerToken()
        pool.deposit(takenToken, for: "room-1", ttl: 0.2) { $0.stopped = true }

        let retrieved = pool.take(for: "room-1", as: PlayerToken.self)
        #expect(retrieved === takenToken)
        #expect(pool.take(for: "room-1", as: PlayerToken.self) == nil)

        let expiredToken = PlayerToken()
        pool.deposit(expiredToken, for: "room-2", ttl: 0.04) { $0.stopped = true }
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(expiredToken.stopped == true)
        #expect(takenToken.stopped == false)
    }
}
