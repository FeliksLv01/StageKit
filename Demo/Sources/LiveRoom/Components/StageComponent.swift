import Combine
import StageKit
import UIKit

@Component("stage")
final class RoomComponent {
    @Injected(\.roomPlayback) private var playbackService
    private var resource: RoomPlaybackResource?
    private var cancellables: Set<AnyCancellable> = []

    lazy var view = {
        let view = UIView()
        view.backgroundColor = RoomStyle.background
        view.accessibilityIdentifier = "stage.host"
        view.accessibilityValue = DemoID.make()
        RoomStyle.pin(RoomScrimView(), to: view)
        return view
    }()

    func bind(_ context: Context) {
        if let state = context.store[.roomState] {
            playbackService.attach(state.playback, in: state.room.id, to: view)
            state.playback.setSource(state.activity.mediaURL, for: state.room)
            state.playback.play()
            resource = state.playback
        }

        context.store.subscribe(to: .mediaURL) { [weak self, weak store = context.store] url in
            guard let self, let state = store?[.roomState] else { return }
            state.playback.setSource(url, for: state.room)
            resource = state.playback
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
        if let backdrop = resource?.backdrop, backdrop.superview === view {
            resource?.pause()
            backdrop.removeFromSuperview()
        }
        resource = nil
    }
}
