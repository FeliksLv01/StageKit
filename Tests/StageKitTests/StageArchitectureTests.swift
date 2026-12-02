import Combine
import StageKit
import Testing

private extension StoreKey where Value == Bool {
    static let liveShouldMute = StoreKey("live.shouldMute")
    static let showOptionalComponent = StoreKey("arch.showOptional")
    static let useExplicitOverride = StoreKey("arch.useExplicitOverride")
}

private extension StoreKey where Value == String {
    static let quickNote = StoreKey("live.quickNote")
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

    init(tag: String = "base") { self.tag = tag }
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

private final class DummyView {}

@MainActor
@Component
private final class AudioComponent: AudioSource, BroadcastListener {
    @Injected(\.dependentService) private var dependent
    @Injected(\.optionalFeature) private var optionalFeature: (any OptionalFeatureProtocol)?
    @Injected private var optionalByType: (any OptionalFeatureProtocol)?

    let streamName = "hls://room"
    var mutedEvents: [Bool] = []
    var receivedPings: [String] = []
    var visibilities: [Visibility] = []
    private var cancellables: Set<AnyCancellable> = []

    func bind(_ context: Context) {
        #expect(dependent.resolvedTag == "base")
        context.store.subscribe(to: .liveShouldMute) { [weak self] muted in
            self?.mutedEvents.append(muted)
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
        store[.showOptionalComponent] == true
    }

    func bind(_ context: Context) {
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
        store[.useExplicitOverride] == true ? [AudioComponent.id] : nil
    }
}

@Suite(.serialized)
@MainActor
struct StageArchitectureTests {
    @Test func storeSupportsCombinePublishersCachingAndTransientEvents() {
        let store = Store()
        var received: [String] = []

        store.set("cached-note", for: .quickNote)
        #expect(store[.quickNote] == "cached-note")

        do {
            let sub = store.publisher(for: .quickNote, replayCached: true)
                .sink { received.append($0) }
            _ = sub
            store.emit("transient-note", for: .quickNote)
        }

        // AnyCancellable deallocated -> should no longer receive updates.
        store.emit("after-cancel", for: .quickNote)
        #expect(received == ["cached-note", "transient-note"])
        #expect(store[.quickNote] == "cached-note")

        store[.quickNote] = nil
        #expect(store[.quickNote] == nil)
    }

    @Test func storeReloadRuntimeScopeServiceDIAndProtocolLookupWorkTogether() throws {
        OverlayPeerComponent.initCount = 0
        let base = BaseService(tag: "base")
        let runtime = try StageRuntime(ArchPage(registerOptional: false, baseInstance: base))

        try runtime.enter(session: "room-A") { $0[.showOptionalComponent] = false }
        #expect(runtime.componentIDs == [AudioComponent.id])
        #expect(OverlayPeerComponent.initCount == 0)

        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        #expect(audio.hasOptionalFeature == false)

        // Combine Store messaging works between host and components without calling enter/reload.
        runtime.store.emit(true, for: .liveShouldMute)
        #expect(audio.mutedEvents == [true])

        // Enabling optional component and calling reload activates OverlayPeerComponent without rebinding AudioComponent.
        runtime.store[.showOptionalComponent] = true
        try runtime.reload()
        #expect(runtime.componentIDs == [AudioComponent.id, OverlayPeerComponent.id])
        let peer = try #require(runtime.component(conformingTo: OverlayPeerComponent.self))
        #expect(peer.discoveredStreamName == "hls://room")

        // Protocol broadcast hits all conforming active components.
        for listener in runtime.components(conformingTo: (any BroadcastListener).self) {
            listener.didReceivePing("hello")
        }
        #expect(audio.receivedPings == ["hello"])
        #expect(peer.receivedPings == ["hello"])

        // Switching sessions preserves .runtime scoped service and clears store cache.
        runtime.store[.quickNote] = "room-A-note"
        try runtime.enter(session: "room-B") { $0[.showOptionalComponent] = true }
        #expect(base.stops == 0)
        #expect(runtime.store[.quickNote] == nil)

        // Explicit selector overrides self-declarations.
        runtime.store[.useExplicitOverride] = true
        try runtime.reload()
        #expect(runtime.componentIDs == [AudioComponent.id])

        // Closing stops .runtime services too.
        try runtime.close()
        #expect(base.stops == 1)
    }

    @Test func optionalInjectedResolvesWhenRegistered() throws {
        let runtime = try StageRuntime(ArchPage(registerOptional: true, baseInstance: BaseService()))
        try runtime.enter(session: "room-A")
        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        #expect(audio.hasOptionalFeature == true)
        try runtime.close()
    }

    @Test func feedVisibilityForwardsToActiveComponents() throws {
        let runtime = try StageRuntime(ArchPage(registerOptional: false, baseInstance: BaseService()))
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
