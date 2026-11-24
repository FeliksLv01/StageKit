import PageComponentKit
import UIKit

struct LiveRoomDefinition: PageDefinition {
    typealias State = RoomState
    typealias Region = RoomRegion
    typealias Content = UIView

    func registerComponents(in registry: PageComponentRegistry<RoomState, UIView>) {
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

    static func layout(for state: RoomState) throws -> [PagePlacement<RoomRegion>] {
        let native = nativeLayout(for: state)
        guard state.mode == .full, state.activity.usesDynamicLayout else { return native }
        let payload = try DynamicLayout.simulatedResponse(for: native, activity: state.activity)
        return try DynamicLayout.receive(payload)
    }

    @PageLayoutBuilder<RoomRegion>
    private static func nativeLayout(for state: RoomState) -> [PagePlacement<RoomRegion>] {
        HeaderComponent.place(in: .header)
        StageComponent.place(in: .stage)
        MessageComponent.place(in: .chat)

        switch state.mode {
        case .preview:
            PreviewToolbarComponent.place(in: .toolbar)
            PreviewEntranceComponent.place(in: .centerEntrance)
        case .full:
            RoomEventWidgetComponent.place(in: .stageTrailing)
            GiftEffectComponent.place(in: .giftEffect)
            switch state.room.kind {
            case .video:
                VideoToolbarComponent.place(in: .toolbar)
                if state.activity.linked { MicComponent.place(in: .belowStage) }
            case .voice:
                VoiceToolbarComponent.place(in: .toolbar)
                MicComponent.place(in: .belowStage)
            case .party:
                PartyToolbarComponent.place(in: .toolbar)
                MicComponent.place(in: .aboveStage)
            }
        }
    }
}
