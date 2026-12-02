import StageKit
import UIKit

@Component("stage")
final class RoomComponent {
    @Injected(\.roomPlayback) private var playbackService
    private var resource: RoomPlaybackResource?

    lazy var view = {
        let view = UIView()
        view.backgroundColor = RoomStyle.background
        view.accessibilityIdentifier = "stage.host"
        view.accessibilityValue = DemoID.make()
        RoomStyle.pin(RoomScrimView(), to: view)
        return view
    }()

    func bind(_ context: Context<RoomState>) {
        update(context.state)
        context.state.playback.play()
    }

    func update(_ state: RoomState) {
        playbackService.attach(state.playback, in: state.room.id, to: view)
        state.playback.setSource(state.activity.mediaURL, for: state.room)
        resource = state.playback
    }

    func unbind() {
        if let backdrop = resource?.backdrop, backdrop.superview === view {
            resource?.pause()
            backdrop.removeFromSuperview()
        }
        resource = nil
    }
}
