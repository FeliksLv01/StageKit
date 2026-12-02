import StageKit
import UIKit

struct LiveRoomDefinition: Stage {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        // Core
        registry.register(HeaderComponent.self)
        registry.register(RoomComponent.self)
        registry.register(MicComponent.self)
        registry.register(MessageComponent.self)

        // Overlays & widgets
        registry.register(DynamicWidgetComponent.self)
        registry.register(RoomEventWidgetComponent.self)
        registry.register(GiftEffectComponent.self)
        registry.register(PreviewEntranceComponent.self)

        // Toolbars
        registry.register(PreviewToolbarComponent.self)
        registry.register(VideoToolbarComponent.self)
        registry.register(VoiceToolbarComponent.self)
        registry.register(PartyToolbarComponent.self)
    }

    func autoRegister(in services: Services) {
        services.registerRoomPlaybackService()
        services.registerPreviewCountdownService()
        services.registerRoomGiftService()
        services.registerRoomChatSimulation()
    }

    static func layout(for state: RoomState) throws -> LayoutNode {
        if state.mode == .full, state.activity.usesDynamicLayout {
            let payload = try DynamicLayout.simulatedResponse(for: state)
            return try DynamicLayout.decode(payload)
        }
        return skeletonLayout()
    }

    /// Pure structural skeleton — knows zero concrete business components.
    /// Registered components self-declare their anchor, ordering, visibility, and sizing.
    static func skeletonLayout() -> LayoutNode {
        ZStack {
            Anchor(.stage)
            Anchor(.giftOverlay)

            VStack(spacing: 0) {
                Anchor(.topBar, layout: .vStack(spacing: RoomLayoutMetrics.topSpacing))
                Spacer(minLength: RoomLayoutMetrics.minStageGap)
                Anchor(.bottomBar, layout: .vStack(spacing: RoomLayoutMetrics.bottomSpacing))
            }
            .padding(RoomLayoutMetrics.contentInsets)
            .safeArea()

            Anchor(.centerOverlay)
            Anchor(.trailingOverlay)
        }
    }
}
