import Combine
import StageKit
import UIKit

@Component("stage")
final class RoomComponent {
    @StoreState private var session: RoomSessionState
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
        if let state = session.roomState {
            playbackService.attach(state.playback, in: state.room.id, to: view)
            state.playback.setSource(state.activity.mediaURL, for: state.room)
            state.playback.play()
            resource = state.playback
        }

        context.store.subscribe(to: RoomMutePulseEvent.self) { [weak self] _ in
            self?.resource?.mute()
        }.store(in: &cancellables)

        session.$mediaURL.dropFirst().sink { [weak self] url in
            guard let self, let state = session.roomState else { return }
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
