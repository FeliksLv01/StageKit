import PageComponentKit

enum RoomRegion: String, Codable, Hashable {
    case header, aboveStage, stage, belowStage, chat, toolbar
    case stageTopTrailing, stageBottomLeading, stageTrailing, centerEntrance, giftEffect

    var layout: PageRegionLayout {
        let top = PageColumn(.top, inset: 14, offsetY: 6, spacing: 8, safeArea: true, zIndex: 2)
        let bottom = PageColumn(.bottom, inset: 14, offsetY: -8, spacing: 10, safeArea: true, zIndex: 3)
        switch self {
        case .stage: return .init(.init(.fill))
        case .giftEffect: return .init(.init(.center, zIndex: 1))
        case .header: return .init(top, order: 0)
        case .aboveStage: return .init(top, order: 1)
        case .stageTopTrailing: return .init(top, order: 2)
        case .belowStage: return .init(bottom, order: 0)
        case .stageBottomLeading: return .init(bottom, order: 1)
        case .chat: return .init(bottom, order: 2)
        case .toolbar: return .init(bottom, order: 3)
        case .stageTrailing: return .init(.init(.center, inset: 14, offsetY: -24, zIndex: 4))
        case .centerEntrance: return .init(.init(.center, offsetY: 52, zIndex: 5))
        }
    }
}
