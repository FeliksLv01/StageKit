import StageKit
import UIKit

@Component("toolbar.preview")
final class PreviewToolbarComponent {
    typealias State = RoomState

    private lazy var view = RoomControlsView(style: .preview)

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.mode == .preview else { return nil }
        return LayoutContribution(in: .bottomBar, order: 2, node: node())
    }

    func makeView() -> RoomControlsView { view }
}

@Component("toolbar.video")
final class VideoToolbarComponent {
    @Injected(\.roomGifting) private var gifts
    private lazy var view = RoomControlsView(style: .video)

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.mode == .full, state.room.kind == .video else { return nil }
        return LayoutContribution(in: .bottomBar, order: 2, node: node())
    }

    func bind(_ context: Context<RoomState>) {
        view.onSendGift = { [weak gifts] in gifts?.send(.flower) }
        update(context.state)
    }

    func unbind() { view.onSendGift = nil }
    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
    func makeView() -> RoomControlsView { view }
}

@Component("toolbar.voice")
final class VoiceToolbarComponent {
    private lazy var view = RoomControlsView(style: .voice)

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.mode == .full, state.room.kind == .voice else { return nil }
        return LayoutContribution(in: .bottomBar, order: 2, node: node())
    }

    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
    func makeView() -> RoomControlsView { view }
}

@Component("toolbar.party")
final class PartyToolbarComponent {
    private lazy var view = RoomControlsView(style: .party)

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.mode == .full, state.room.kind == .party else { return nil }
        return LayoutContribution(in: .bottomBar, order: 2, node: node())
    }

    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
    func makeView() -> RoomControlsView { view }
}
