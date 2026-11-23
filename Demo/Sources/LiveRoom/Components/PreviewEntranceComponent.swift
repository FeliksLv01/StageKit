import PageComponentKit
import UIKit

@PageComponent
final class PreviewEntranceComponent {
    @PageInjected(\.previewCountdown) private var countdown
    private lazy var view = PreviewEntranceView()

    func bind(_ context: PageContext<RoomState>) {
        view.onReset = { [weak countdown] enabled in countdown?.reset(enabled: enabled) }
        countdown.canAdvance = { [weak view] in view?.canAdvance?() == true }
        let duration = countdown.duration
        countdown.onUpdate = { [weak view] remaining in
            view?.setRemaining(remaining, progress: remaining.map { 1 - $0 / duration } ?? 0)
        }
        countdown.onFinish = { [weak view] in view?.onEnter?() }
    }

    func unbind() {
        view.setRemaining(nil)
        view.onReset = nil
    }

    func makeView() -> PreviewEntranceView { view }
}
