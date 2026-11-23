import Foundation

@MainActor
enum DynamicLayout {
    static func export(_ layout: RoomLayoutInfo) throws -> Data {
        try JSONEncoder().encode(layout)
    }

    static func receive(_ data: Data) throws -> RoomLayoutInfo {
        try JSONDecoder().decode(RoomLayoutInfo.self, from: data)
    }

    // 模拟布局来源收到当前布局后，下发新的布局描述。
    static func simulateUpdate(to data: Data, activity: RoomActivity) throws -> Data {
        var layout = try receive(data)
        if let index = layout.items.firstIndex(where: { $0.component == MicComponent.id.rawValue }) {
            let region = layout.items[index].region
            layout.items[index].region = region == .aboveStage ? .belowStage : .aboveStage
        }
        if activity.showsWidget {
            let region: RoomRegion = activity.widgetAtBottom ? .stageBottomLeading : .stageTopTrailing
            layout.items.append(.init(DynamicWidgetComponent.id, region))
            layout.widgetSize = activity.widgetAtBottom ? .init(width: 152, height: 46) : .init(width: 122, height: 34)
        }
        return try export(layout)
    }
}
