import PageComponentKit
import UIKit

@PageComponent("toolbar.preview")
final class PreviewToolbarComponent {
    typealias State = RoomState

    private lazy var view = RoomControlsView(style: .preview)

    func makeView() -> RoomControlsView { view }
}

@PageComponent("toolbar.video")
final class VideoToolbarComponent {
    @PageInjected(\.roomGifting) private var gifts
    private lazy var view = RoomControlsView(style: .video)

    func bind(_ context: PageContext<RoomState>) {
        view.onSendGift = { [weak gifts] in gifts?.send(.flower) }
        update(context.state)
    }

    func unbind() { view.onSendGift = nil }
    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
    func makeView() -> RoomControlsView { view }
}

@PageComponent("toolbar.voice")
final class VoiceToolbarComponent {
    private lazy var view = RoomControlsView(style: .voice)

    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
    func makeView() -> RoomControlsView { view }
}

@PageComponent("toolbar.party")
final class PartyToolbarComponent {
    private lazy var view = RoomControlsView(style: .party)

    func update(_ state: RoomState) { view.updateLink(state.activity.linked) }
    func makeView() -> RoomControlsView { view }
}
