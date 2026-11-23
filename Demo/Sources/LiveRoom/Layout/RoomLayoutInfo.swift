import Foundation
import PageComponentKit

enum RoomRegion: String, Codable, Hashable {
    case header, aboveStage, stage, belowStage, chat, toolbar
    case stageTopTrailing, stageBottomLeading, stageTrailing, centerEntrance, giftEffect
}

struct RoomLayoutInfo: Codable {
    struct Item: Codable {
        let component: String
        var region: RoomRegion

        @MainActor
        init(_ id: PageComponentID, _ region: RoomRegion) {
            component = id.rawValue
            self.region = region
        }
    }

    struct WidgetSize: Codable {
        let width: Double
        let height: Double
    }

    var items: [Item]
    var widgetSize: WidgetSize?
}

@MainActor
protocol RoomLayoutProviding {
    func layout(for activity: RoomActivity) -> RoomLayoutInfo
}

@MainActor
struct PreviewLayout: RoomLayoutProviding {
    func layout(for activity: RoomActivity) -> RoomLayoutInfo {
        RoomLayoutInfo(items: [
            .init(HeaderComponent.id, .header),
            .init(StageComponent.id, .stage),
            .init(MessageComponent.id, .chat),
            .init(PreviewToolbarComponent.id, .toolbar),
            .init(PreviewEntranceComponent.id, .centerEntrance),
        ])
    }
}

@MainActor
struct FullRoomLayout: RoomLayoutProviding {
    let kind: RoomKind

    func layout(for activity: RoomActivity) -> RoomLayoutInfo {
        var items: [RoomLayoutInfo.Item] = [
            .init(HeaderComponent.id, .header),
            .init(StageComponent.id, .stage),
            .init(RoomEventWidgetComponent.id, .stageTrailing),
            .init(GiftEffectComponent.id, .giftEffect),
        ]
        switch kind {
        case .video:
            items.append(.init(VideoToolbarComponent.id, .toolbar))
            if activity.linked {
                items.append(.init(MicComponent.id, .belowStage))
            }
        case .voice:
            items.append(.init(VoiceToolbarComponent.id, .toolbar))
            items.append(.init(MicComponent.id, .belowStage))
        case .party:
            items.append(.init(PartyToolbarComponent.id, .toolbar))
            items.append(.init(MicComponent.id, .aboveStage))
        }
        items.append(.init(MessageComponent.id, .chat))
        return RoomLayoutInfo(items: items)
    }
}
