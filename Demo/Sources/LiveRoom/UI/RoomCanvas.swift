import PageComponentKit
import UIKit

@MainActor
final class RoomCanvas: UIView {
    private lazy var topStack: PagePassThroughStackView = {
        let stack = PagePassThroughStackView(axis: .vertical, spacing: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var bottomStack: PagePassThroughStackView = {
        let stack = PagePassThroughStackView(axis: .vertical, spacing: 10)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private lazy var host = PageLayoutHost<LiveRoomDefinition> { [unowned self] region in
        switch region {
        case .stage:
            .pin(to: self, below: topStack)
        case .giftEffect:
            .mount(in: self, below: topStack) { gift in
                let width = gift.widthAnchor.constraint(equalTo: self.widthAnchor, multiplier: 0.88)
                width.priority = .defaultHigh
                return [
                    gift.centerXAnchor.constraint(equalTo: self.centerXAnchor),
                    gift.centerYAnchor.constraint(equalTo: self.centerYAnchor),
                    width,
                    gift.widthAnchor.constraint(lessThanOrEqualToConstant: 354),
                    gift.widthAnchor.constraint(equalTo: gift.heightAnchor),
                ]
            }
        case .header:
            .stack(topStack, order: 0)
        case .aboveStage:
            .stack(topStack, order: 1)
        case .stageTopTrailing:
            .stack(topStack, order: 2, alignment: .trailing)
        case .belowStage:
            .stack(bottomStack, order: 0)
        case .stageBottomLeading:
            .stack(bottomStack, order: 1, alignment: .leading)
        case .chat:
            .stack(bottomStack, order: 2)
        case .toolbar:
            .stack(bottomStack, order: 3)
        case .stageTrailing:
            .mount(in: self) { widget in
                [
                    widget.trailingAnchor.constraint(equalTo: self.trailingAnchor, constant: -14),
                    widget.centerYAnchor.constraint(equalTo: self.centerYAnchor, constant: -24),
                ]
            }
        case .centerEntrance:
            .mount(in: self) { entrance in
                [
                    entrance.centerXAnchor.constraint(equalTo: self.centerXAnchor),
                    entrance.centerYAnchor.constraint(equalTo: self.centerYAnchor, constant: 52),
                ]
            }
        }
    }

    static func roomHost() -> RoomCanvas {
        RoomCanvas()
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        layoutMargins = .zero
        // The pager supplies the presenting controller's safe area as margins.
        insetsLayoutMarginsFromSafeArea = false
        setupLayout()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.viewDidLayoutSubviews()
    }

    func attach(to runtime: PageRuntime<LiveRoomDefinition>) {
        host.attach(to: runtime)
    }

    func onMount<C: PageComponent>(_ component: C.Type, perform: @escaping (C.Content) -> Void)
    where C.State == LiveRoomDefinition.State {
        host.onMount(component, perform: perform)
    }

    func viewWillAppear(_ animated: Bool) { host.viewWillAppear(animated) }
    func viewDidAppear(_ animated: Bool) { host.viewDidAppear(animated) }
    func viewWillDisappear(_ animated: Bool) { host.viewWillDisappear(animated) }
    func viewDidDisappear(_ animated: Bool) { host.viewDidDisappear(animated) }

    func snapshot(of stage: UIView?) -> UIView? {
        guard window != nil, let stage, let snapshot = stage.snapshotView(afterScreenUpdates: false) else { return nil }
        snapshot.frame = stage.convert(stage.bounds, to: self)
        addSubview(snapshot)
        return snapshot
    }

    private func setupLayout() {
        addSubview(topStack)
        addSubview(bottomStack)

        let guide = layoutMarginsGuide
        let verticalSeparation = topStack.bottomAnchor.constraint(lessThanOrEqualTo: bottomStack.topAnchor, constant: -8)
        verticalSeparation.priority = .defaultHigh

        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: guide.topAnchor, constant: 6),
            topStack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 14),
            topStack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -14),

            bottomStack.bottomAnchor.constraint(equalTo: guide.bottomAnchor, constant: -8),
            bottomStack.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 14),
            bottomStack.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -14),
            verticalSeparation,
        ])
    }
}
