import PageComponentKit
import UIKit

struct LiveRoomDefinition: PageDefinition {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        // Core
        registry.register(HeaderComponent.self)
        registry.register(StageComponent.self)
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

    func autoRegister(in services: PageServices) {
        services.registerRoomPlaybackService()
        services.registerPreviewCountdownService()
        services.registerRoomGiftService()
        services.registerRoomChatSimulation()
    }

    static func layout(for state: RoomState) throws -> PageLayoutNode {
        if state.mode == .full, state.activity.usesDynamicLayout {
            let payload = try DynamicLayout.simulatedResponse(for: state)
            return try DynamicLayout.decode(payload)
        }
        return nativeLayout(for: state)
    }

    static func nativeLayout(for state: RoomState) -> PageLayoutNode {
        PageZStack {
            StageComponent.node().fill()

            if state.mode == .full {
                GiftEffectComponent.node()
                    .frame(relativeWidth: 0.88, maxWidth: 354, aspectRatio: 1)
            }

            PageVStack(spacing: 0) {
                PageVStack(spacing: RoomLayoutMetrics.topSpacing) {
                    HeaderComponent.node()
                    if state.mode == .full, state.room.kind == .party {
                        MicComponent.node()
                    }
                }

                PageSpacer(minLength: RoomLayoutMetrics.minStageGap)

                PageVStack(spacing: RoomLayoutMetrics.bottomSpacing) {
                    if state.mode == .full {
                        switch state.room.kind {
                        case .video where state.activity.linked:
                            MicComponent.node()
                        case .voice:
                            MicComponent.node()
                        default:
                            PageLayoutNode.empty
                        }
                    }

                    MessageComponent.node()

                    switch state.mode {
                    case .preview:
                        PreviewToolbarComponent.node()
                    case .full:
                        switch state.room.kind {
                        case .video: VideoToolbarComponent.node()
                        case .voice: VoiceToolbarComponent.node()
                        case .party: PartyToolbarComponent.node()
                        }
                    }
                }
            }
            .padding(RoomLayoutMetrics.contentInsets)
            .safeArea()

            switch state.mode {
            case .preview:
                PreviewEntranceComponent.node()
                    .offset(y: 52)
            case .full:
                RoomEventWidgetComponent.node()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                    .offset(x: -14, y: -24)
            }
        }
    }
}
