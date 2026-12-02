import StageKit
import UIKit

@Component
final class PreviewEntranceComponent {
    @Injected(\.previewCountdown) private var countdown
    lazy var view = PreviewEntranceView()

    static func isActive(in store: Store) -> Bool {
        store.session.roomState?.mode == .preview
    }

    func bind(_ context: Context) {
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
}
