import Foundation
import PageComponentKit

@MainActor
enum DynamicLayout {
    typealias Placement = PagePlacement<RoomRegion>

    private struct Payload: Codable {
        struct Item: Codable {
            let component: String
            var region: RoomRegion
        }

        var items: [Item]
    }

    static func receive(_ data: Data) throws -> [Placement] {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        return payload.items.map { item in
            Placement(PageComponentID(item.component), in: item.region)
        }
    }

    static func simulatedResponse(for baseline: [Placement], activity: RoomActivity) throws -> Data {
        var items = baseline.map { Payload.Item(component: $0.component.rawValue, region: $0.region) }
        if let index = items.firstIndex(where: { $0.component == MicComponent.id.rawValue }) {
            items[index].region = items[index].region == .aboveStage ? .belowStage : .aboveStage
        }
        if activity.showsWidget {
            items.append(.init(
                component: DynamicWidgetComponent.id.rawValue,
                region: activity.widgetAtBottom ? .stageBottomLeading : .stageTopTrailing
            ))
        }
        return try JSONEncoder().encode(Payload(items: items))
    }
}
