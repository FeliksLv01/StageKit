import Combine
import StageKit
import UIKit

@Component("room-event")
final class RoomEventWidgetComponent {
    @StoreState private var session: RoomSessionState
    lazy var view = RoomEventWidgetView()
    private var cancellables: Set<AnyCancellable> = []

    static func isActive(in store: Store) -> Bool {
        store.session.roomState?.mode == .full
    }

    func bind(_ context: Context) {
        session.$roomState.compactMap { $0 }.sink { [weak self] state in
            self?.view.update(state.room.kind)
        }.store(in: &cancellables)
    }

    func unbind() {
        cancellables.removeAll()
    }
}

final class RoomEventWidgetView: UIButton {
    var onOpen: (() -> Void)?

    init() {
        super.init(frame: .zero)
        addAction(UIAction { [weak self] _ in self?.onOpen?() }, for: .touchUpInside)
        accessibilityIdentifier = "room.event-widget"
        contentHorizontalAlignment = .center
        contentVerticalAlignment = .center
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var intrinsicContentSize: CGSize {
        CGSize(width: 64, height: 66)
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        intrinsicContentSize
    }

    func update(_ kind: RoomKind) {
        let event = kind.widget
        guard configuration?.title != event.title else { return }
        var button = UIButton.Configuration.filled()
        button.title = event.title
        button.image = UIImage(systemName: event.symbol)?.withTintColor(RoomStyle.accent, renderingMode: .alwaysOriginal)
        button.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
        button.imagePlacement = .top
        button.imagePadding = 5
        button.titleAlignment = .center
        button.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 4, bottom: 6, trailing: 4)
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

@Component
final class GiftEffectComponent {
    @Injected(\.roomGifting) private var gifts
    lazy var view = PackedAlphaGiftView()
    private var giftSubscription: AnyCancellable?

    static func isActive(in store: Store) -> Bool {
        store.session.roomState?.mode == .full
    }

    func bind(_ context: Context) {
        giftSubscription = gifts.sentGifts.sink { [weak self] event in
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
}
