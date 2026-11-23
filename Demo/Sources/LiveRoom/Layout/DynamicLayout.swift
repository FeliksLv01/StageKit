import Foundation
import PageComponentKit

@MainActor
enum DynamicLayout {
    typealias Placement = PagePlacement<RoomRegion>

    private struct Payload: Codable {
        struct Item: Codable {
            let component: String
            var region: RoomRegion
            var style: PagePlacementStyle?
        }
        struct LegacySize: Codable {
            let width: Double
            let height: Double
        }

        var items: [Item]
        var widgetSize: LegacySize?
    }

    static func receive(_ data: Data, baseline: [Placement]) throws -> [Placement] {
        let payload = try JSONDecoder().decode(Payload.self, from: data)
        return payload.items.map { item in
            let id = PageComponentID(item.component)
            var style = item.style ?? baseline.first { $0.component == id }?.style ?? .init()
            if item.style == nil, item.component == DynamicWidgetComponent.id.rawValue, let size = payload.widgetSize {
                style = .init(alignment: item.region == .stageTopTrailing ? .trailing : .leading,
                              width: size.width, height: size.height)
            }
            return Placement(id, in: item.region).styled(style)
        }
    }

    static func simulatedResponse(for baseline: [Placement], activity: RoomActivity) throws -> Data {
        var items = baseline.map { Payload.Item(component: $0.component.rawValue, region: $0.region, style: $0.style) }
        if let index = items.firstIndex(where: { $0.component == MicComponent.id.rawValue }) {
            items[index].region = items[index].region == .aboveStage ? .belowStage : .aboveStage
        }
        if activity.showsWidget {
            let bottom = activity.widgetAtBottom
            items.append(.init(component: DynamicWidgetComponent.id.rawValue,
                               region: bottom ? .stageBottomLeading : .stageTopTrailing,
                               style: .init(alignment: bottom ? .leading : .trailing,
                                            width: bottom ? 152 : 122, height: bottom ? 46 : 34)))
        }
        return try JSONEncoder().encode(Payload(items: items))
    }
}
