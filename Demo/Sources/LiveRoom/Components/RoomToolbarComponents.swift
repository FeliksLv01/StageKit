import Combine
import StageKit
import UIKit

@Component("toolbar.preview")
final class PreviewToolbarComponent {
    lazy var view = RoomControlsView(style: .preview)

    static func isActive(in store: Store) -> Bool {
        store[.roomState]?.mode == .preview
    }
}

@Component("toolbar.video")
final class VideoToolbarComponent {
    @Injected(\.roomGifting) private var gifts
    lazy var view = RoomControlsView(style: .video)
    private var cancellables: Set<AnyCancellable> = []

    static func isActive(in store: Store) -> Bool {
        guard let state = store[.roomState] else { return false }
        return state.mode == .full && state.room.kind == .video
    }

    func bind(_ context: Context) {
        view.onSendGift = { [weak gifts] in gifts?.send(.flower) }
        context.store.subscribe(to: .isLinked, replayCached: true) { [weak self] linked in
            self?.view.updateLink(linked)
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
        view.onSendGift = nil
    }
}

@Component("toolbar.voice")
final class VoiceToolbarComponent {
    lazy var view = RoomControlsView(style: .voice)
    private var cancellables: Set<AnyCancellable> = []

    static func isActive(in store: Store) -> Bool {
        guard let state = store[.roomState] else { return false }
        return state.mode == .full && state.room.kind == .voice
    }

    func bind(_ context: Context) {
        context.store.subscribe(to: .isLinked, replayCached: true) { [weak self] linked in
            self?.view.updateLink(linked)
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
    }
}

@Component("toolbar.party")
final class PartyToolbarComponent {
    lazy var view = RoomControlsView(style: .party)
    private var cancellables: Set<AnyCancellable> = []

    static func isActive(in store: Store) -> Bool {
        guard let state = store[.roomState] else { return false }
        return state.mode == .full && state.room.kind == .party
    }

    func bind(_ context: Context) {
        context.store.subscribe(to: .isLinked, replayCached: true) { [weak self] linked in
            self?.view.updateLink(linked)
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
    }
}
