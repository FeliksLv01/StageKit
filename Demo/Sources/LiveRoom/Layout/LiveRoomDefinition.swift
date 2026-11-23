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

    static var services: [PageServiceRegistration] {
        [
            .init(RoomPlaybackService.self, make: RoomPlaybackService.init),
            .init(PreviewCountdownService.self, make: PreviewCountdownService.init),
            .init(RoomGiftService.self, make: RoomGiftService.init),
        ]
    }

    static func layout(for state: RoomState) -> [PagePlacement<RoomRegion>] {
        state.layout.items.map { PagePlacement(PageComponentID($0.component), in: $0.region) }
    }
}
