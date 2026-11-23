import Combine
import PageComponentKit
import UIKit

@PageComponent("room-event")
final class RoomEventWidgetComponent {
    private lazy var view = RoomEventWidgetView()

    func update(_ state: RoomState) {
        view.update(state.room.kind)
    }

    func makeView() -> UIView { view }
}

final class RoomEventWidgetView: UIButton {
    var onOpen: (() -> Void)?

    init() {
        super.init(frame: .zero)
        addAction(UIAction { [weak self] _ in self?.onOpen?() }, for: .touchUpInside)
        accessibilityIdentifier = "room.event-widget"
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 64),
            heightAnchor.constraint(equalToConstant: 66),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(_ kind: RoomKind) {
        let event = kind.widget
        guard configuration?.title != event.title else { return }
        var button = UIButton.Configuration.filled()
        button.title = event.title
        button.image = UIImage(systemName: event.symbol)?.withTintColor(RoomStyle.accent, renderingMode: .alwaysOriginal)
        button.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
        button.imagePlacement = .top
        button.imagePadding = 5
        button.contentInsets = .zero
        button.baseBackgroundColor = RoomStyle.overlay
        button.baseForegroundColor = .white
        button.cornerStyle = .fixed
        button.background.cornerRadius = 16
        button.background.strokeWidth = 1
        button.background.strokeColor = RoomStyle.accent.withAlphaComponent(0.45)
        button.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = .systemFont(ofSize: 11, weight: .semibold)
            return attributes
        }
        configuration = button
        accessibilityLabel = event.title
    }
}

@PageComponent("gift-effect", services: [RoomGiftService.self])
final class GiftEffectComponent {
    private lazy var view = PackedAlphaGiftView()
    private var giftSubscription: AnyCancellable?

    func bind(_ context: PageContext<RoomState>) {
        giftSubscription = context.service(RoomGiftService.self)?.sentGifts.sink { [weak self] event in
            guard let self,
                  let url = Bundle.main.url(forResource: event.gift.effectResource, withExtension: "mp4") else { return }
            view.play(url)
        }
    }

    func unbind() {
        giftSubscription?.cancel()
        giftSubscription = nil
        view.stop()
    }

    func makeView() -> UIView { view }
}
