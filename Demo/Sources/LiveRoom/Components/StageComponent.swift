import PageComponentKit
import UIKit

@PageComponent
final class StageComponent {
    @PageInjected(\.roomPlayback) private var playbackService
    private var resource: RoomPlaybackResource?

    private lazy var host = {
        let view = UIView()
        view.backgroundColor = RoomStyle.background
        view.accessibilityIdentifier = "stage.host"
        view.accessibilityValue = DemoID.make()
        RoomStyle.pin(RoomScrimView(), to: view)
        return view
    }()

    func bind(_ context: PageContext<RoomState>) {
        update(context.state)
        context.state.playback.play()
    }

    func update(_ state: RoomState) {
        playbackService.attach(state.playback, in: state.room.id, to: host)
        state.playback.setSource(state.activity.mediaURL, for: state.room)
        resource = state.playback
    }

    func unbind() {
        if let backdrop = resource?.backdrop, backdrop.superview === host {
            resource?.pause()
            backdrop.removeFromSuperview()
        }
        resource = nil
    }

    func makeView() -> UIView { host }
}
