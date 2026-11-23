import PageComponentKit
import UIKit

@PageComponent("preview-entrance", services: [PreviewCountdownService.self])
final class PreviewEntranceComponent {
    private lazy var view = PreviewEntranceView()

    func bind(_ context: PageContext<RoomState>) {
        let service = context.service(PreviewCountdownService.self)
        view.countdown = service
        service?.canAdvance = { [weak view] in view?.canAdvance?() == true }
        service?.onUpdate = { [weak view] remaining in view?.setRemaining(remaining) }
        service?.onFinish = { [weak view] in view?.onEnter?() }
    }

    func unbind() {
        view.setRemaining(nil)
        view.countdown = nil
    }

    func makeView() -> UIView { view }
}
