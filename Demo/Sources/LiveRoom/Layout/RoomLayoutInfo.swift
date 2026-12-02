import Combine
import SnapKit
import StageKit
import UIKit

extension Store {
    var session: RoomSessionState { state() }
    var chat: RoomChatState { state() }
    var link: RoomLinkState { state() }
}

extension AnchorID {
    static let content: AnchorID = "content"
}

@MainActor
final class RoomSessionState: StageState {
    @Published var roomState: RoomState?
    @Published var mediaURL: URL?
}

@MainActor
final class RoomChatState: StageState {
    @Published var messages: [RoomMessage] = []
}

@MainActor
final class RoomLinkState: StageState {
    @Published var isLinked = false
}

struct RoomMutePulseEvent {}

// MARK: - 1. Pure Frame Layout (Default — Zero Auto Layout Constraints on Canvas)

/// High-performance pure-frame `StageLayout` for `LiveRoomDefinition`.
/// Computes every component's `CGRect` directly inside `layoutSubviews(in:)` with zero constraint solving.
@MainActor
final class LiveRoomFrameLayout: StageLayout {
    func update(in ctx: StageLayoutContext) {
        // Ensure views are in frame-based mode (important when hot-swapping from SnapKit).
        for id in ctx.componentIDs {
            ctx.view(for: id)?.translatesAutoresizingMaskIntoConstraints = true
        }
    }

    func layoutSubviews(in ctx: StageLayoutContext) {
        guard let state = ctx.store.session.roomState else { return }
        let bounds = ctx.canvas.bounds
        guard bounds.width > 0, bounds.height > 0 else { return }

        let safe = ctx.safeAreaInsets
        let contentX = safe.left + 14
        let contentWidth = max(0, bounds.width - safe.left - safe.right - 28)

        let dynamicSpec: DynamicLayout.Spec? = if state.mode == .full, state.activity.usesDynamicLayout {
            try? DynamicLayout.decode(DynamicLayout.simulatedResponse(for: state))
        } else {
            nil
        }

        // 1. Background stage fills full canvas.
        if let stage = ctx.view(for: RoomComponent.self) {
            setFrame(CGRect(origin: .zero, size: bounds.size), on: stage)
        }

        // 2. Centered square gift overlay (88% width, max 354pt).
        if let gift = ctx.view(for: GiftEffectComponent.self) {
            let side = min(bounds.width * 0.88, 354)
            let frame = CGRect(
                x: (bounds.width - side) / 2,
                y: (bounds.height - side) / 2,
                width: side,
                height: side
            )
            setFrame(frame, on: gift)
        }

        // 3. Top vertical flow (pure CGRect arithmetic).
        let micAtTop = dynamicSpec?.micAtTop ?? (state.mode == .full && state.room.kind == .party)
        var topY = safe.top + 6

        if let header = ctx.view(for: HeaderComponent.self) {
            let h = measuredHeight(of: header, maxWidth: contentWidth)
            setFrame(CGRect(x: contentX, y: topY, width: contentWidth, height: h), on: header)
            topY += h + 8
        }
        if micAtTop, let mic = ctx.view(for: MicComponent.self) {
            let h = measuredHeight(of: mic, maxWidth: contentWidth)
            setFrame(CGRect(x: contentX, y: topY, width: contentWidth, height: h), on: mic)
            topY += h + 8
        }
        if let spec = dynamicSpec, spec.widgetPosition == .topTrailing,
           let widget = ctx.view(for: DynamicWidgetComponent.self) {
            let frame = CGRect(
                x: contentX + contentWidth - spec.widgetWidth,
                y: topY,
                width: spec.widgetWidth,
                height: spec.widgetHeight
            )
            setFrame(frame, on: widget)
        }

        // 4. Bottom vertical flow (bottom-up pure CGRect arithmetic).
        var bottomY = bounds.height - safe.bottom - 8

        let activeToolbar: UIView? =
            ctx.view(for: PreviewToolbarComponent.self)
            ?? ctx.view(for: VideoToolbarComponent.self)
            ?? ctx.view(for: VoiceToolbarComponent.self)
            ?? ctx.view(for: PartyToolbarComponent.self)

        if let toolbar = activeToolbar {
            let h = measuredHeight(of: toolbar, maxWidth: contentWidth)
            bottomY -= h
            setFrame(CGRect(x: contentX, y: bottomY, width: contentWidth, height: h), on: toolbar)
            bottomY -= 10
        }
        if let chat = ctx.view(for: MessageComponent.self) {
            let h = measuredHeight(of: chat, maxWidth: contentWidth)
            bottomY -= h
            setFrame(CGRect(x: contentX, y: bottomY, width: contentWidth, height: h), on: chat)
            bottomY -= 10
        }
        if let spec = dynamicSpec, spec.widgetPosition == .bottomLeading,
           let widget = ctx.view(for: DynamicWidgetComponent.self) {
            bottomY -= spec.widgetHeight
            setFrame(
                CGRect(x: contentX, y: bottomY, width: spec.widgetWidth, height: spec.widgetHeight),
                on: widget
            )
            bottomY -= 10
        }
        if !micAtTop, let mic = ctx.view(for: MicComponent.self) {
            let h = measuredHeight(of: mic, maxWidth: contentWidth)
            bottomY -= h
            setFrame(CGRect(x: contentX, y: bottomY, width: contentWidth, height: h), on: mic)
        }

        // 5. Floating overlays.
        if let eventWidget = ctx.view(for: RoomEventWidgetComponent.self) {
            let size = measuredSize(of: eventWidget, maxWidth: contentWidth)
            let frame = CGRect(
                x: bounds.width - 14 - size.width,
                y: (bounds.height - size.height) / 2 - 24,
                width: size.width,
                height: size.height
            )
            setFrame(frame, on: eventWidget)
        }
        if let entrance = ctx.view(for: PreviewEntranceComponent.self) {
            let size = measuredSize(of: entrance, maxWidth: contentWidth)
            let frame = CGRect(
                x: (bounds.width - size.width) / 2,
                y: (bounds.height - size.height) / 2 + 52,
                width: size.width,
                height: size.height
            )
            setFrame(frame, on: entrance)
        }
    }

    private func setFrame(_ frame: CGRect, on view: UIView) {
        if view.frame != frame {
            view.frame = frame
        }
    }

    private func measuredHeight(of view: UIView, maxWidth: CGFloat) -> CGFloat {
        let wasTranslating = view.translatesAutoresizingMaskIntoConstraints
        view.translatesAutoresizingMaskIntoConstraints = false
        let size = view.systemLayoutSizeFitting(
            CGSize(width: maxWidth, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required,
            verticalFittingPriority: .fittingSizeLevel
        )
        view.translatesAutoresizingMaskIntoConstraints = wasTranslating
        return ceil(size.height)
    }

    private func measuredSize(of view: UIView, maxWidth: CGFloat) -> CGSize {
        let fitted = view.sizeThatFits(CGSize(width: maxWidth, height: .greatestFiniteMagnitude))
        if fitted.width > 0, fitted.height > 0 {
            return CGSize(width: min(ceil(fitted.width), maxWidth), height: ceil(fitted.height))
        }
        let wasTranslating = view.translatesAutoresizingMaskIntoConstraints
        view.translatesAutoresizingMaskIntoConstraints = false
        let size = view.systemLayoutSizeFitting(
            UIView.layoutFittingCompressedSize,
            withHorizontalFittingPriority: .fittingSizeLevel,
            verticalFittingPriority: .fittingSizeLevel
        )
        view.translatesAutoresizingMaskIntoConstraints = wasTranslating
        return CGSize(width: min(ceil(size.width), maxWidth), height: ceil(size.height))
    }
}

// MARK: - 2. SnapKit Layout (Alternative — Flat UILayoutGuide + SnapKit DSL)

/// SnapKit-based `StageLayout` demonstrating how third-party constraint DSLs plug directly into `StageCanvas`
/// with zero `UIStackView`s and seamless runtime hot-swapping.
@MainActor
final class LiveRoomSnapKitLayout: StageLayout {
    func prepare(in ctx: StageLayoutContext) {
        let content = ctx.guide(for: .content)
        content.snp.remakeConstraints { make in
            make.top.equalTo(ctx.canvas.layoutMarginsGuide).offset(6)
            make.leading.equalTo(ctx.canvas.layoutMarginsGuide).offset(14)
            make.trailing.equalTo(ctx.canvas.layoutMarginsGuide).inset(14)
            make.bottom.equalTo(ctx.canvas.layoutMarginsGuide).inset(8)
        }
    }

    func update(in ctx: StageLayoutContext) {
        guard let state = ctx.store.session.roomState else { return }
        let canvas = ctx.canvas
        let content = ctx.guide(for: .content)

        let dynamicSpec: DynamicLayout.Spec? = if state.mode == .full, state.activity.usesDynamicLayout {
            try? DynamicLayout.decode(DynamicLayout.simulatedResponse(for: state))
        } else {
            nil
        }

        // 1. Background stage.
        if let stage = ctx.view(for: RoomComponent.self) {
            stage.snp.remakeConstraints { make in
                make.edges.equalTo(canvas)
            }
        }

        // 2. Centered square gift overlay.
        if let gift = ctx.view(for: GiftEffectComponent.self) {
            gift.snp.remakeConstraints { make in
                make.center.equalTo(canvas)
                make.width.equalTo(canvas).multipliedBy(0.88).priority(.high)
                make.width.lessThanOrEqualTo(354)
                make.height.equalTo(gift.snp.width)
            }
        }

        // 3. Top chain.
        let micAtTop = dynamicSpec?.micAtTop ?? (state.mode == .full && state.room.kind == .party)
        var previousTop: UIView?

        func pinToTop(_ view: UIView, trailingOnly: Bool = false) {
            view.snp.remakeConstraints { make in
                if let previousTop {
                    make.top.equalTo(previousTop.snp.bottom).offset(8)
                } else {
                    make.top.equalTo(content.snp.top)
                }
                if trailingOnly {
                    make.trailing.equalTo(content.snp.trailing)
                } else {
                    make.leading.trailing.equalTo(content)
                }
            }
            previousTop = view
        }

        if let header = ctx.view(for: HeaderComponent.self) {
            pinToTop(header)
        }
        if micAtTop, let mic = ctx.view(for: MicComponent.self) {
            pinToTop(mic)
        }
        if let spec = dynamicSpec, spec.widgetPosition == .topTrailing,
           let widget = ctx.view(for: DynamicWidgetComponent.self) {
            widget.snp.remakeConstraints { make in
                if let previousTop {
                    make.top.equalTo(previousTop.snp.bottom).offset(8)
                } else {
                    make.top.equalTo(content.snp.top)
                }
                make.trailing.equalTo(content.snp.trailing)
                make.width.equalTo(spec.widgetWidth)
                make.height.equalTo(spec.widgetHeight)
            }
            previousTop = widget
        }

        // 4. Bottom chain.
        var previousBottom: UIView?

        func pinToBottom(_ view: UIView) {
            view.snp.remakeConstraints { make in
                if let previousBottom {
                    make.bottom.equalTo(previousBottom.snp.top).offset(-10)
                } else {
                    make.bottom.equalTo(content.snp.bottom)
                }
                make.leading.trailing.equalTo(content)
            }
            previousBottom = view
        }

        let activeToolbar: UIView? =
            ctx.view(for: PreviewToolbarComponent.self)
            ?? ctx.view(for: VideoToolbarComponent.self)
            ?? ctx.view(for: VoiceToolbarComponent.self)
            ?? ctx.view(for: PartyToolbarComponent.self)
        if let toolbar = activeToolbar {
            pinToBottom(toolbar)
        }
        if let chat = ctx.view(for: MessageComponent.self) {
            pinToBottom(chat)
        }
        if let spec = dynamicSpec, spec.widgetPosition == .bottomLeading,
           let widget = ctx.view(for: DynamicWidgetComponent.self) {
            widget.snp.remakeConstraints { make in
                if let previousBottom {
                    make.bottom.equalTo(previousBottom.snp.top).offset(-10)
                } else {
                    make.bottom.equalTo(content.snp.bottom)
                }
                make.leading.equalTo(content.snp.leading)
                make.width.equalTo(spec.widgetWidth)
                make.height.equalTo(spec.widgetHeight)
            }
            previousBottom = widget
        }
        if !micAtTop, let mic = ctx.view(for: MicComponent.self) {
            pinToBottom(mic)
        }

        // 5. Floating overlays.
        if let eventWidget = ctx.view(for: RoomEventWidgetComponent.self) {
            eventWidget.snp.remakeConstraints { make in
                make.trailing.equalTo(canvas).inset(14)
                make.centerY.equalTo(canvas).offset(-24)
            }
        }
        if let entrance = ctx.view(for: PreviewEntranceComponent.self) {
            entrance.snp.remakeConstraints { make in
                make.centerX.equalTo(canvas)
                make.centerY.equalTo(canvas).offset(52)
            }
        }
    }

    func teardown(in ctx: StageLayoutContext) {
        ctx.guide(for: .content).snp.removeConstraints()
        for id in ctx.componentIDs {
            ctx.view(for: id)?.snp.removeConstraints()
        }
    }
}
