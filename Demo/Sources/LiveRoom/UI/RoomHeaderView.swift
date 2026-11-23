import UIKit

final class RoomHeaderView: UIView {
    enum Action {
        case audience, ranking, leave
    }

    var onAction: ((Action) -> Void)?

    private lazy var avatar = {
        let label = RoomStyle.label(size: 15, weight: .bold)
        label.textAlignment = .center
        label.textColor = RoomStyle.background
        label.backgroundColor = RoomStyle.accent
        label.layer.cornerRadius = 11
        label.clipsToBounds = true
        return label
    }()
    private lazy var host = RoomStyle.label(size: 15, weight: .bold)
    private lazy var title = {
        let label = RoomStyle.label(size: 11, weight: .semibold)
        label.textColor = RoomStyle.secondary
        label.accessibilityIdentifier = "room.title"
        return label
    }()
    private lazy var audience = RoomStyle.overlayButton(
        symbol: "person.2.fill", label: "在线人数", id: "room.audience"
    ) { [weak self] in self?.onAction?(.audience) }
    private lazy var ranking = RoomStyle.overlayButton(
        "人气榜", symbol: "trophy.fill", label: "人气榜", id: "room.ranking"
    ) { [weak self] in self?.onAction?(.ranking) }
    private lazy var close = RoomStyle.overlayButton(
        symbol: "xmark", label: "返回直播 Tab", id: "room.leave"
    ) { [weak self] in self?.onAction?(.leave) }
    private lazy var heat = {
        let label = RoomStyle.label(size: 12, weight: .semibold)
        label.textColor = RoomStyle.accent
        label.accessibilityIdentifier = "room.heat"
        return label
    }()
    private lazy var mode = {
        let label = RoomStyle.label(size: 11, weight: .semibold)
        label.textColor = RoomStyle.secondary
        label.accessibilityIdentifier = "room.mode"
        return label
    }()

    init() {
        super.init(frame: .zero)
        let names = RoomStyle.stack([host, title], spacing: 3)
        let identity = RoomStyle.stack([avatar, names], spacing: 8, axis: .horizontal)
        identity.alignment = .center
        identity.isLayoutMarginsRelativeArrangement = true
        identity.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 12)
        identity.backgroundColor = RoomStyle.overlay
        identity.layer.cornerRadius = 15
        identity.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        let main = RoomStyle.stack([identity, UIView(), audience, close], spacing: 8, axis: .horizontal)
        main.alignment = .center
        let meta = RoomStyle.stack([ranking, heat, UIView(), mode], spacing: 8, axis: .horizontal)
        meta.alignment = .center
        let stack = RoomStyle.stack([main, meta], spacing: 4)
        RoomStyle.pin(stack, to: self)

        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: 36),
            avatar.heightAnchor.constraint(equalToConstant: 36),
            close.widthAnchor.constraint(equalToConstant: 44),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func update(room: Room, mode: RoomMode) {
        host.text = room.host
        avatar.text = String(room.host.prefix(1))
        title.text = room.title
        let count = room.audience.formatted()
        audience.configuration?.title = count
        audience.accessibilityLabel = "在线人数 \(count)"
        heat.text = "人气 \(room.heat)"
        close.isHidden = mode == .preview
    }

    func updatePage(mode: RoomMode, index: Int, total: Int) {
        let title = mode == .preview ? "直播预览" : "全屏直播间"
        self.mode.text = "\(title)  \(index + 1)/\(total)"
    }
}
