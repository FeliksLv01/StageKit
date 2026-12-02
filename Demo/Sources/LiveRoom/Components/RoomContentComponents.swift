import StageKit
import UIKit

@Component
final class HeaderComponent {
    lazy var view = RoomHeaderView()

    func update(_ state: RoomState) {
        view.update(room: state.room, mode: state.mode)
        view.updatePage(mode: state.mode, index: state.index, total: state.count)
    }
}

@Component("messages")
final class MessageComponent {
    private var renderedRoom: SessionID?
    lazy var view = RoomChatFeedView()

    func update(_ state: RoomState) {
        let compact = state.mode == .preview
        let limit = compact ? 2 : 12
        let messages = Array((state.room.seedMessages + state.activity.messages).suffix(limit))
        view.render(messages, compact: compact, reset: renderedRoom != state.room.id)
        renderedRoom = state.room.id
    }
}

@Component
final class MicComponent {
    lazy var view = {
        let label = RoomStyle.label(size: 13, weight: .semibold)
        label.textAlignment = .center
        label.backgroundColor = RoomStyle.overlay
        label.layer.cornerRadius = 12
        label.clipsToBounds = true
        label.heightAnchor.constraint(equalToConstant: 38).isActive = true
        label.accessibilityIdentifier = "room.mic"
        return label
    }()

    static func isActive(for state: RoomState) -> Bool {
        guard state.mode == .full else { return false }
        switch state.room.kind {
        case .party, .voice: return true
        case .video: return state.activity.linked
        }
    }

    func update(_ state: RoomState) {
        switch (state.room.kind, state.activity.linked) {
        case (.party, true): view.text = "派对麦位 · 2 人在麦"
        case (.party, false): view.text = "派对麦位 · 1 人在麦"
        case (.voice, false): view.text = "语音麦位 · 等待连麦"
        default: view.text = "连麦中 · 主播和听众"
        }
    }
}
