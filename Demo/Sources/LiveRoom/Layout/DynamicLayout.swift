import Foundation
import StageKit

@MainActor
enum DynamicLayout {
    static func decode(_ data: Data) throws -> LayoutNode {
        try JSONDecoder().decode(LayoutNode.self, from: data)
    }

    /// Simulates a server-driven JSON `LayoutNode` tree that repositions the mic bar
    /// and dynamically inserts, moves, and resizes `DynamicWidgetComponent`.
    static func simulatedResponse(for state: RoomState) throws -> Data {
        let activity = state.activity
        let micAtTop = state.room.kind != .party && (state.room.kind == .voice || activity.linked)
        let micAtBottom = state.room.kind == .party

        let widgetNode: LayoutNode = if activity.showsWidget {
            DynamicWidgetComponent.node()
                .frame(
                    width: activity.widgetAtBottom ? 152 : 122,
                    height: activity.widgetAtBottom ? 46 : 34
                )
                .frame(
                    maxWidth: .infinity,
                    alignment: activity.widgetAtBottom ? .leading : .trailing
                )
        } else {
            .empty
        }

        let tree = ZStack {
            RoomComponent.node().fill()

            GiftEffectComponent.node()
                .frame(relativeWidth: 0.88, maxWidth: 354, aspectRatio: 1)

            VStack(spacing: 0) {
                VStack(spacing: RoomLayoutMetrics.topSpacing) {
                    HeaderComponent.node()
                    if micAtTop { MicComponent.node() }
                    if activity.showsWidget, !activity.widgetAtBottom { widgetNode }
                }

                Spacer(minLength: RoomLayoutMetrics.minStageGap)

                VStack(spacing: RoomLayoutMetrics.bottomSpacing) {
                    if micAtBottom { MicComponent.node() }
                    if activity.showsWidget, activity.widgetAtBottom { widgetNode }
                    MessageComponent.node()
                    switch state.room.kind {
                    case .video: VideoToolbarComponent.node()
                    case .voice: VoiceToolbarComponent.node()
                    case .party: PartyToolbarComponent.node()
                    }
                }
            }
            .padding(RoomLayoutMetrics.contentInsets)
            .safeArea()

            RoomEventWidgetComponent.node()
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .offset(x: -14, y: -24)
        }

        return try JSONEncoder().encode(tree)
    }
}
