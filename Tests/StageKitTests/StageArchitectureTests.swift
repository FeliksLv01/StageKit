import CoreGraphics
import StageKit
import Testing

// MARK: - DataBoard & Protocol Communication Fixtures

private extension DataKey where Value == Bool {
    static let liveShouldMute = DataKey("live.shouldMute")
}

private extension DataKey where Value == String {
    static let quickNote = DataKey("live.quickNote")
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

private struct ArchState {
    var showOptionalComponent = false
    var useExplicitOverride = false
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
    private var subscriptions: Set<DataSubscription> = []

    static func layoutContribution(for state: ArchState) -> LayoutContribution? {
        LayoutContribution(in: "top", order: 0, node: node())
    }

    func bind(_ context: Context<ArchState>) {
        #expect(dependent.resolvedTag == "base")
        context.dataBoard.subscribe(to: .liveShouldMute) { [weak self] muted in
            self?.mutedEvents.append(muted)
        }.store(in: &subscriptions)
    }

    func unbind() {
        subscriptions.removeAll()
    }

    func visibilityDidChange(_ visibility: Visibility) {
        visibilities.append(visibility)
    }

    func didReceivePing(_ value: String) {
        receivedPings.append(value)
    }

    var hasOptionalFeature: Bool { optionalFeature?.enabled == true && optionalByType?.enabled == true }

    func makeView() -> DummyView { DummyView() }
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

    static func layoutContribution(for state: ArchState) -> LayoutContribution? {
        guard state.showOptionalComponent else { return nil }
        return LayoutContribution(in: "top", order: 1, node: node())
    }

    func bind(_ context: Context<ArchState>) {
        discoveredStreamName = context.component(conformingTo: (any AudioSource).self)?.streamName
    }

    func didReceivePing(_ value: String) {
        receivedPings.append(value)
    }

    func makeView() -> DummyView { DummyView() }
}

@MainActor
private struct ArchPage: Stage {
    typealias State = ArchState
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

    static func layout(for state: ArchState) -> LayoutNode {
        if state.useExplicitOverride {
            // Explicit layout overrides anchor self-declarations.
            return AudioComponent.node()
        }
        return VStack {
            Anchor("top", layout: .vStack(spacing: 8))
        }
    }
}

@Suite(.serialized)
@MainActor
struct StageArchitectureTests {
    @Test func dataBoardSupportsReactiveSubscriptionCachingAndAutoCancellation() {
        let board = DataBoard()
        var received: [String] = []

        board.send("cached-note", for: .quickNote, cache: true)
        #expect(board.value(for: .quickNote) == "cached-note")

        do {
            let sub = board.subscribe(to: .quickNote, replayCached: true) { received.append($0) }
            _ = sub
            board.send("live-note", for: .quickNote, cache: false)
        }

        // Subscription deallocated -> should no longer receive updates.
        board.send("after-cancel", for: .quickNote, cache: false)
        #expect(received == ["cached-note", "live-note"])
        #expect(board.value(for: .quickNote) == "cached-note")

        board.removeValue(for: .quickNote)
        #expect(board.value(for: .quickNote) == nil)
    }

    @Test func anchorContributionsRuntimeScopeServiceDIAndProtocolLookupWorkTogether() throws {
        OverlayPeerComponent.initCount = 0
        let base = BaseService(tag: "base")
        let runtime = try StageRuntime(ArchPage(registerOptional: false, baseInstance: base))

        // Only AudioComponent contributes when showOptionalComponent == false;
        // OverlayPeerComponent is never even instantiated.
        try runtime.apply(.init(showOptionalComponent: false), session: "room-A")
        #expect(runtime.componentIDs == [AudioComponent.id])
        #expect(OverlayPeerComponent.initCount == 0)

        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        #expect(audio.hasOptionalFeature == false)

        // DataBoard messaging works between host and components.
        runtime.dataBoard.send(true, for: .liveShouldMute)
        #expect(audio.mutedEvents == [true])

        // Enabling optional component expands the "top" anchor in declared order.
        try runtime.apply(.init(showOptionalComponent: true), session: "room-A")
        #expect(runtime.componentIDs == [AudioComponent.id, OverlayPeerComponent.id])
        let peer = try #require(runtime.component(conformingTo: OverlayPeerComponent.self))
        #expect(peer.discoveredStreamName == "hls://room")

        // Protocol broadcast hits all conforming active components.
        for listener in runtime.components(conformingTo: (any BroadcastListener).self) {
            listener.didReceivePing("hello")
        }
        #expect(audio.receivedPings == ["hello"])
        #expect(peer.receivedPings == ["hello"])

        // Switching sessions preserves .runtime scoped service and clears dataBoard.
        runtime.dataBoard.send("room-A-note", for: .quickNote, cache: true)
        try runtime.apply(.init(showOptionalComponent: true), session: "room-B")
        #expect(base.stops == 0)
        #expect(runtime.dataBoard.value(for: .quickNote) == nil)

        // Explicit layout overrides self-declarations.
        try runtime.apply(.init(showOptionalComponent: true, useExplicitOverride: true), session: "room-B")
        #expect(runtime.componentIDs == [AudioComponent.id])

        // Closing stops .runtime services too.
        try runtime.close()
        #expect(base.stops == 1)
    }

    @Test func optionalInjectedResolvesWhenRegistered() throws {
        let runtime = try StageRuntime(ArchPage(registerOptional: true, baseInstance: BaseService()))
        try runtime.apply(.init(), session: "room-A")
        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))
        #expect(audio.hasOptionalFeature == true)
        try runtime.close()
    }

    @Test func feedVisibilityForwardsToActiveAndNewlyEnteringComponents() throws {
        let runtime = try StageRuntime(ArchPage(registerOptional: false, baseInstance: BaseService()))
        try runtime.apply(.init(), session: "room-A")
        let audio = try #require(runtime.component(conformingTo: AudioComponent.self))

        runtime.setVisibility(.willCenter)
        runtime.setVisibility(.centered)
        runtime.setVisibility(.centered) // duplicate ignored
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
        pool.deposit(takenToken, for: "room-1", ttl: .milliseconds(200)) { $0.stopped = true }

        let retrieved = pool.take(for: "room-1", as: PlayerToken.self)
        #expect(retrieved === takenToken)
        #expect(pool.take(for: "room-1", as: PlayerToken.self) == nil)

        let expiredToken = PlayerToken()
        pool.deposit(expiredToken, for: "room-2", ttl: .milliseconds(40)) { $0.stopped = true }
        try await Task.sleep(for: .milliseconds(100))
        #expect(expiredToken.stopped == true)
        #expect(takenToken.stopped == false)
    }
}
