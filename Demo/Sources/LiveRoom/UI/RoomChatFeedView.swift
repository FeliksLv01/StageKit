import UIKit

final class RoomChatFeedView: UIView {
    private struct Bubble {
        let message: RoomMessage
        let view: UIStackView
        let label: UILabel
    }

    private var bubbles: [Bubble] = []
    private var needsInitialOffset = false

    private lazy var scroll = {
        let view = UIScrollView()
        view.isScrollEnabled = false
        view.showsVerticalScrollIndicator = false
        view.contentInsetAdjustmentBehavior = .never
        view.accessibilityIdentifier = "room.chat-feed"
        return view
    }()
    private lazy var rows = {
        let view = RoomStyle.stack(spacing: 5)
        view.alignment = .leading
        return view
    }()
    private lazy var viewportHeight = heightAnchor.constraint(equalToConstant: 116)

    init() {
        super.init(frame: .zero)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        addSubview(scroll)
        rows.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(rows)
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            viewportHeight,
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.84),
            rows.topAnchor.constraint(equalTo: content.topAnchor),
            rows.bottomAnchor.constraint(equalTo: content.bottomAnchor),
            rows.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            rows.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        if needsInitialOffset, scroll.bounds.height > 0 {
            scroll.layoutIfNeeded()
            scroll.contentOffset.y = latestOffset
            needsInitialOffset = false
        }
    }

    func render(_ messages: [RoomMessage], compact: Bool, reset: Bool) {
        guard reset || messages != bubbles.map(\.message) else { return }

        let previousOffset = scroll.layer.presentation()?.bounds.minY ?? scroll.contentOffset.y
        let animate = !reset && !compact && !bubbles.isEmpty && window != nil && !UIAccessibility.isReduceMotionEnabled
        let incomingIDs = Set(messages.map(\.id))
        let rowSpacing = rows.spacing
        var removedHeight: CGFloat = 0

        UIView.performWithoutAnimation {
            viewportHeight.constant = compact ? 54 : 116
            bubbles.last?.label.accessibilityIdentifier = nil
            bubbles.removeAll { bubble in
                guard reset || !incomingIDs.contains(bubble.message.id) else { return false }
                removedHeight += bubble.view.bounds.height + rowSpacing
                bubble.view.removeFromSuperview()
                return true
            }
            let retainedIDs = Set(bubbles.map { $0.message.id })
            for message in messages where !retainedIDs.contains(message.id) {
                append(message)
            }
            bubbles.last?.label.accessibilityIdentifier = "room.message"

            layoutIfNeeded()
            scroll.layoutIfNeeded()
            if scroll.bounds.height == 0 { needsInitialOffset = true }
            let offset = animate ? max(0, min(latestOffset, previousOffset - removedHeight)) : latestOffset
            scroll.contentOffset.y = offset
        }

        if animate {
            let target = latestOffset
            UIView.animate(withDuration: 0.21, delay: 0, options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]) {
                self.scroll.contentOffset.y = target
            }
        }
    }

    private var latestOffset: CGFloat {
        max(0, scroll.contentSize.height - scroll.bounds.height)
    }

    private func append(_ message: RoomMessage) {
        let label = RoomStyle.label(size: 13, weight: .medium)
        label.numberOfLines = 2
        let text = NSMutableAttributedString(
            string: "\(message.sender)  ",
            attributes: [.foregroundColor: RoomStyle.accent, .font: UIFont.systemFont(ofSize: 13, weight: .semibold)]
        )
        text.append(NSAttributedString(string: message.text))
        label.attributedText = text

        let bubble = RoomStyle.stack([label])
        bubble.isLayoutMarginsRelativeArrangement = true
        bubble.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
        bubble.backgroundColor = RoomStyle.overlay
        bubble.layer.cornerRadius = 10
        rows.addArrangedSubview(bubble)
        bubble.widthAnchor.constraint(lessThanOrEqualTo: rows.widthAnchor).isActive = true
        bubbles.append(Bubble(message: message, view: bubble, label: label))
    }
}
