import StageKit
import UIKit

@Component
final class PreviewEntranceComponent {
    @Injected(\.previewCountdown) private var countdown
    private lazy var view = PreviewEntranceView()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.mode == .preview else { return nil }
        return LayoutContribution(in: .centerOverlay, node: node().offset(y: 52))
    }

    func bind(_ context: Context<RoomState>) {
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
