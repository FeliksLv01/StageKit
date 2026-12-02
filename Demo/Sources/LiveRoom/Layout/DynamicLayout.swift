import Foundation
import StageKit

@MainActor
enum DynamicLayout {
    struct Spec: Codable, Equatable {
        enum Position: String, Codable { case topTrailing, bottomLeading }

        var micAtTop: Bool
        var showsWidget: Bool
        var widgetPosition: Position
        var widgetWidth: CGFloat
        var widgetHeight: CGFloat
    }

    static func decode(_ data: Data) throws -> Spec {
        try JSONDecoder().decode(Spec.self, from: data)
    }

    /// Simulates a server-driven JSON layout specification driven by current room business state.
    static func simulatedResponse(for state: RoomState) throws -> Data {
        let activity = state.activity
        let spec = Spec(
            micAtTop: state.room.kind != .party && (state.room.kind == .voice || activity.linked),
            showsWidget: activity.showsWidget,
            widgetPosition: activity.widgetAtBottom ? .bottomLeading : .topTrailing,
            widgetWidth: activity.widgetAtBottom ? 152 : 122,
            widgetHeight: activity.widgetAtBottom ? 46 : 34
        )
        return try JSONEncoder().encode(spec)
    }
}
