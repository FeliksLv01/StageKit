import StageKit
import UIKit

@Component
final class HeaderComponent {
    private lazy var view = RoomHeaderView()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        LayoutContribution(in: .topBar, order: 0, node: node())
    }

    func update(_ state: RoomState) {
        view.update(room: state.room, mode: state.mode)
        view.updatePage(mode: state.mode, index: state.index, total: state.count)
    }
    func makeView() -> RoomHeaderView { view }
}

@Component("messages")
final class MessageComponent {
    private var renderedRoom: SessionID?
    private lazy var view = RoomChatFeedView()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        LayoutContribution(in: .bottomBar, order: 1, node: node())
    }

    func update(_ state: RoomState) {
        let compact = state.mode == .preview
        let limit = compact ? 2 : 12
        let messages = Array((state.room.seedMessages + state.activity.messages).suffix(limit))
        view.render(messages, compact: compact, reset: renderedRoom != state.room.id)
        renderedRoom = state.room.id
    }

    func makeView() -> RoomChatFeedView { view }
}

@Component
final class MicComponent {
    private lazy var label = {
        let label = RoomStyle.label(size: 13, weight: .semibold)
        label.textAlignment = .center
        label.backgroundColor = RoomStyle.overlay
        label.layer.cornerRadius = 12
        label.clipsToBounds = true
        label.heightAnchor.constraint(equalToConstant: 38).isActive = true
        label.accessibilityIdentifier = "room.mic"
        return label
    }()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.mode == .full else { return nil }
        switch state.room.kind {
        case .party:
            return LayoutContribution(in: .topBar, order: 1, node: node())
        case .voice:
            return LayoutContribution(in: .bottomBar, order: 0, node: node())
        case .video where state.activity.linked:
            return LayoutContribution(in: .bottomBar, order: 0, node: node())
        case .video:
            return nil
        }
    }

    func update(_ state: RoomState) {
        switch (state.room.kind, state.activity.linked) {
        case (.party, true): label.text = "派对麦位 · 2 人在麦"
        case (.party, false): label.text = "派对麦位 · 1 人在麦"
        case (.voice, false): label.text = "语音麦位 · 等待连麦"
        default: label.text = "连麦中 · 主播和听众"
        }
    }

    func makeView() -> UIView { label }
}
