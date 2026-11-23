import PageComponentKit
import UIKit

final class RoomCanvas: UIView {
    private lazy var header = RoomStyle.stack()
    private lazy var aboveStage = RoomStyle.stack()
    private lazy var stage = RoomStyle.stack()
    private lazy var belowStage = RoomStyle.stack()
    private lazy var chat = {
        let stack = RoomStyle.stack()
        stack.alignment = .leading
        return stack
    }()
    private lazy var topTrailing = {
        let stack = RoomStyle.stack()
        stack.alignment = .trailing
        return stack
    }()
    private lazy var bottomLeading = {
        let stack = RoomStyle.stack()
        stack.alignment = .leading
        return stack
    }()
    private lazy var toolbar = RoomStyle.stack()
    private lazy var sideWidget = RoomStyle.stack()
    private lazy var centerEntrance = RoomStyle.stack()
    private lazy var giftEffect = {
        let stack = RoomStyle.stack()
        stack.isUserInteractionEnabled = false
        return stack
    }()
    private lazy var scrim = RoomScrimView()
    private lazy var top = RoomStyle.stack([header, aboveStage, topTrailing], spacing: 8)
    private lazy var bottom = RoomStyle.stack([belowStage, bottomLeading, chat, toolbar], spacing: 10)
    private lazy var topInset = top.topAnchor.constraint(equalTo: topAnchor, constant: 6)
    private lazy var bottomInset = bottom.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8)

    init() {
        super.init(frame: .zero)
        RoomStyle.pin(stage, to: self)
        RoomStyle.pin(scrim, to: self)

        for overlay in [giftEffect, top, bottom, sideWidget, centerEntrance] {
            overlay.translatesAutoresizingMaskIntoConstraints = false
            addSubview(overlay)
        }

        let separateOverlays = top.bottomAnchor.constraint(lessThanOrEqualTo: bottom.topAnchor, constant: -8)
        separateOverlays.priority = .defaultHigh
        let preferredEffectWidth = giftEffect.widthAnchor.constraint(equalTo: widthAnchor, multiplier: 0.88)
        preferredEffectWidth.priority = .defaultHigh
        NSLayoutConstraint.activate([
            topInset,
            giftEffect.centerXAnchor.constraint(equalTo: centerXAnchor),
            giftEffect.centerYAnchor.constraint(equalTo: centerYAnchor),
            giftEffect.widthAnchor.constraint(lessThanOrEqualToConstant: 354),
            giftEffect.heightAnchor.constraint(equalTo: giftEffect.widthAnchor),
            preferredEffectWidth,
            sideWidget.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            sideWidget.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -24),
            centerEntrance.centerXAnchor.constraint(equalTo: centerXAnchor),
            centerEntrance.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 52),
            top.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            top.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            bottomInset,
            bottom.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            bottom.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            separateOverlays,
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func setContentInsets(_ insets: UIEdgeInsets) {
        topInset.constant = insets.top + 6
        bottomInset.constant = -insets.bottom - 8
    }

    func render(_ runtime: PageRuntime<LiveRoomDefinition>) {
        var byRegion: [RoomRegion: [UIView]] = [:]
        for placement in runtime.placements {
            if let view = runtime.view(for: placement.component) {
                byRegion[placement.region, default: []].append(view)
            }
        }

        let stacks: [(RoomRegion, UIStackView)] = [
            (.stage, stage), (.header, header), (.aboveStage, aboveStage), (.belowStage, belowStage), (.chat, chat),
            (.stageTopTrailing, topTrailing), (.stageBottomLeading, bottomLeading), (.toolbar, toolbar),
            (.stageTrailing, sideWidget), (.centerEntrance, centerEntrance), (.giftEffect, giftEffect),
        ]
        for (region, stack) in stacks {
            let views = byRegion[region, default: []]
            for oldView in stack.arrangedSubviews where !views.contains(oldView) {
                oldView.removeFromSuperview()
            }
        }
        for (region, stack) in stacks {
            let views = byRegion[region, default: []]
            for (index, view) in views.enumerated() {
                if stack.arrangedSubviews.indices.contains(index), stack.arrangedSubviews[index] === view {
                    continue
                }
                stack.removeArrangedSubview(view)
                stack.insertArrangedSubview(view, at: index)
                if region == .chat {
                    view.widthAnchor.constraint(equalTo: stack.widthAnchor, multiplier: 0.84).isActive = true
                }
            }
            stack.isHidden = views.isEmpty
        }
    }

    func holdStageSnapshot() -> UIView? {
        guard window != nil, let snapshot = stage.snapshotView(afterScreenUpdates: false) else { return nil }
        snapshot.frame = stage.bounds
        snapshot.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stage.addSubview(snapshot)
        return snapshot
    }
}
