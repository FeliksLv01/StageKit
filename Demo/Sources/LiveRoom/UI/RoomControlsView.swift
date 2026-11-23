import UIKit

final class RoomControlsView: UIStackView {
    enum Style {
        case preview, video, voice, party
    }

    enum Action {
        case compose, link, gift, requestSong
    }

    var onAction: ((Action) -> Void)?
    var onSendGift: (() -> Void)?

    private let style: Style

    private lazy var compose = {
        let title: String? = switch style {
        case .preview, .video: "说点什么…"
        case .voice: "聊一句…"
        case .party: nil
        }
        let button = RoomStyle.overlayButton(title, symbol: "bubble", label: "发一条消息", id: "room.send") { [weak self] in
            self?.onAction?(.compose)
        }
        if title != nil { button.contentHorizontalAlignment = .leading }
        return button
    }()
    private lazy var link = RoomStyle.overlayButton(
        style == .voice ? "上麦" : nil,
        symbol: style == .voice ? "waveform" : "mic",
        label: style == .voice ? "上麦" : "连麦",
        id: "room.link",
        accented: style == .voice
    ) { [weak self] in self?.onAction?(.link) }
    private lazy var gift = RoomStyle.overlayButton(
        symbol: "gift", label: "礼物", id: "room.gift", accented: true
    ) { [weak self] in self?.onAction?(.gift) }
    private lazy var requestSong = RoomStyle.overlayButton(
        "点一首歌", symbol: "music.note", label: "点一首歌", id: "room.song", accented: true
    ) { [weak self] in self?.onAction?(.requestSong) }
    private lazy var more = {
        let button = RoomStyle.overlayButton(symbol: "ellipsis", label: "更多", id: "room.more")
        button.showsMenuAsPrimaryAction = true
        return button
    }()

    init(style: Style) {
        self.style = style
        super.init(frame: .zero)
        axis = .horizontal
        spacing = 8

        let items: [UIView]
        let icons: [UIButton]
        switch style {
        case .preview:
            items = [UIView(), more]
            icons = [more]
        case .video:
            items = [compose, link, gift, more]
            icons = [link, gift, more]
        case .voice:
            items = [compose, link, more]
            icons = [more]
            link.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        case .party:
            items = [requestSong, compose, link, more]
            icons = [compose, link, more]
        }
        for button in items { addArrangedSubview(button) }
        for button in icons { button.widthAnchor.constraint(equalToConstant: 44).isActive = true }
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    func updateLink(_ linked: Bool) {
        if style == .voice {
            let title = linked ? "下麦" : "上麦"
            link.configuration?.title = title
            link.accessibilityLabel = title
        } else {
            link.configuration?.image = UIImage(systemName: linked ? "mic.fill" : "mic")
            link.accessibilityLabel = linked ? "结束连麦" : "连麦"
        }
    }

    func setMenu(_ menu: UIMenu) { more.menu = menu }
}

final class RoomInfoSheet: UIViewController {
    private let heading: String
    private var detail: String
    private let detailID: String

    private lazy var bodyLabel = {
        let label = RoomStyle.label(detail, size: 15, weight: .medium)
        label.textColor = RoomStyle.secondary
        label.numberOfLines = 0
        label.accessibilityIdentifier = detailID
        return label
    }()

    init(heading: String, detail: String, detailID: String) {
        self.heading = heading
        self.detail = detail
        self.detailID = detailID
        super.init(nibName: nil, bundle: nil)
        modalPresentationStyle = .pageSheet
        sheetPresentationController?.detents = [.medium()]
        sheetPresentationController?.prefersGrabberVisible = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = RoomStyle.panel
        let header = RoomStyle.label(heading, size: 24, weight: .bold)
        let done = RoomStyle.overlayButton(
            symbol: "xmark", label: "关闭", id: "room.sheet.close"
        ) { [weak self] in self?.dismiss(animated: true) }
        done.widthAnchor.constraint(equalToConstant: 44).isActive = true
        let titleRow = RoomStyle.stack([header, UIView(), done], spacing: 8, axis: .horizontal)
        titleRow.alignment = .center
        let stack = RoomStyle.stack([titleRow, bodyLabel], spacing: 16)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 26),
        ])
    }

    func updateDetail(_ detail: String) {
        self.detail = detail
        if isViewLoaded { bodyLabel.text = detail }
    }
}
