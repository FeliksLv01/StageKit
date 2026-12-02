import Combine
import StageKit
import UIKit

@Component
final class HeaderComponent {
    @StoreState private var session: RoomSessionState
    lazy var view = RoomHeaderView()
    private var cancellables: Set<AnyCancellable> = []

    func bind(_ context: Context) {
        session.$roomState.compactMap { $0 }.sink { [weak self] state in
            self?.view.update(room: state.room, mode: state.mode)
            self?.view.updatePage(mode: state.mode, index: state.index, total: state.count)
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
    }
}

@Component("messages")
final class MessageComponent {
    @StoreState private var session: RoomSessionState
    @StoreState private var chat: RoomChatState
    private var renderedRoom: SessionID?
    lazy var view = RoomChatFeedView()
    private var cancellables: Set<AnyCancellable> = []

    func bind(_ context: Context) {
        let sessionID = context.session
        chat.$messages.sink { [weak self] allMessages in
            guard let self else { return }
            let compact = session.roomState?.mode == .preview
            let limit = compact ? 2 : 12
            let messages = Array(allMessages.suffix(limit))
            view.render(messages, compact: compact, reset: renderedRoom != sessionID)
            renderedRoom = sessionID
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
    }
}

@Component
final class MicComponent {
    @StoreState private var session: RoomSessionState
    @StoreState private var link: RoomLinkState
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

    private var cancellables: Set<AnyCancellable> = []

    static func isActive(in store: Store) -> Bool {
        guard let state = store.session.roomState, state.mode == .full else { return false }
        switch state.room.kind {
        case .party, .voice: return true
        case .video: return state.activity.linked
        }
    }

    func bind(_ context: Context) {
        link.$isLinked.sink { [weak self] linked in
            guard let self, let kind = session.roomState?.room.kind else { return }
            switch (kind, linked) {
            case (.party, true): view.text = "派对麦位 · 2 人在麦"
            case (.party, false): view.text = "派对麦位 · 1 人在麦"
            case (.voice, false): view.text = "语音麦位 · 等待连麦"
            default: view.text = "连麦中 · 主播和听众"
            }
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
    }
}
