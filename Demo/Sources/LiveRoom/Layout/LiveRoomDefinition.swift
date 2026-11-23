import PageComponentKit
import UIKit

@PageManifest(
    HeaderComponent.self, StageComponent.self, MicComponent.self, MessageComponent.self, DynamicWidgetComponent.self,
    RoomEventWidgetComponent.self, GiftEffectComponent.self, PreviewEntranceComponent.self,
    PreviewToolbarComponent.self, VideoToolbarComponent.self, VoiceToolbarComponent.self, PartyToolbarComponent.self
)
struct LiveRoomDefinition {
    typealias State = RoomState
    typealias Region = RoomRegion
    typealias Content = UIView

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
        return try DynamicLayout.receive(payload, baseline: native)
    }

    @PageLayoutBuilder<RoomRegion>
    private static func nativeLayout(for state: RoomState) -> [PagePlacement<RoomRegion>] {
        HeaderComponent.place(in: .header)
        StageComponent.place(in: .stage)
        MessageComponent.place(in: .chat).styled(.init(alignment: .leading, widthFraction: 0.84))

        switch state.mode {
        case .preview:
            PreviewToolbarComponent.place(in: .toolbar)
            PreviewEntranceComponent.place(in: .centerEntrance).styled(.init(alignment: .center))
        case .full:
            RoomEventWidgetComponent.place(in: .stageTrailing).styled(.init(alignment: .trailing))
            GiftEffectComponent.place(in: .giftEffect).styled(.init(widthFraction: 0.88, maxWidth: 354, aspectRatio: 1))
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
