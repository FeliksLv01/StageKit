import StageKit
import UIKit

@Component("toolbar.preview")
final class PreviewToolbarComponent {
    typealias State = RoomState

    lazy var view = RoomControlsView(style: .preview)

    static func isActive(for state: RoomState) -> Bool {
        state.mode == .preview
    }
}

@Component("toolbar.video")
final class VideoToolbarComponent {
    @Injected(\.roomGifting) private var gifts
    lazy var view = RoomControlsView(style: .video)

    static func isActive(for state: RoomState) -> Bool {
        state.mode == .full && state.room.kind == .video
    }

    func bind(_ context: Context<RoomState>) {
        view.onSendGift = { [weak gifts] in gifts?.send(.flower) }
        update(context.state)
    }

    func unbind() { view.onSendGift = nil }
    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
}

@Component("toolbar.voice")
final class VoiceToolbarComponent {
    lazy var view = RoomControlsView(style: .voice)

    static func isActive(for state: RoomState) -> Bool {
        state.mode == .full && state.room.kind == .voice
    }

    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
}

@Component("toolbar.party")
final class PartyToolbarComponent {
    lazy var view = RoomControlsView(style: .party)

    static func isActive(for state: RoomState) -> Bool {
        state.mode == .full && state.room.kind == .party
    }

    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
}
