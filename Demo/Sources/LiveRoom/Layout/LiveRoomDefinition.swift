import StageKit
import UIKit

struct LiveRoomDefinition: Stage {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        // Registered in back-to-front z-order; each component self-declares `isActive(for:)`.
        registry.register(RoomComponent.self)
        registry.register(GiftEffectComponent.self)
        registry.register(HeaderComponent.self)
        registry.register(MicComponent.self)
        registry.register(DynamicWidgetComponent.self)
        registry.register(MessageComponent.self)
        registry.register(PreviewToolbarComponent.self)
        registry.register(VideoToolbarComponent.self)
        registry.register(VoiceToolbarComponent.self)
        registry.register(PartyToolbarComponent.self)
        registry.register(PreviewEntranceComponent.self)
        registry.register(RoomEventWidgetComponent.self)
    }

    func autoRegister(in services: Services) {
        services.registerRoomPlaybackService()
        services.registerPreviewCountdownService()
        services.registerRoomGiftService()
        services.registerRoomChatSimulation()
    }
}
