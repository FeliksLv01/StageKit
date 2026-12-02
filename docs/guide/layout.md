# Pluggable Layout

`StageKit` intentionally separates component lifecycle management from layout engines. `StageCanvas` keeps all active component views **completely flat** as direct subviews in z-order and delegates geometry to a pluggable `StageLayout`.

## The `StageLayout` Protocol

All four methods have default empty implementations — override only what your chosen layout paradigm needs:

```swift
@MainActor
public protocol StageLayout<State>: AnyObject {
    associatedtype State

    func prepare(in context: StageLayoutContext<State>)
    func update(in context: StageLayoutContext<State>)
    func layoutSubviews(in context: StageLayoutContext<State>)
    func teardown(in context: StageLayoutContext<State>)
}
```

## Frame vs. SnapKit (Side-by-Side)

::: code-group

```swift [Pure Frame (Zero Constraints)]
@MainActor
final class LiveRoomFrameLayout: StageLayout {
    func update(in ctx: StageLayoutContext<RoomState>) {
        for id in ctx.componentIDs {
            ctx.view(for: id)?.translatesAutoresizingMaskIntoConstraints = true
        }
    }

    func layoutSubviews(in ctx: StageLayoutContext<RoomState>) {
        let bounds = ctx.canvas.bounds
        let safe = ctx.safeAreaInsets
        let width = max(0, bounds.width - safe.left - safe.right - 28)

        ctx.view(for: RoomComponent.self)?.frame = bounds

        var topY = safe.top + 6
        if let header = ctx.view(for: HeaderComponent.self) {
            let h = header.systemLayoutSizeFitting(
                CGSize(width: width, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required,
                verticalFittingPriority: .fittingSizeLevel
            ).height
            header.frame = CGRect(x: safe.left + 14, y: topY, width: width, height: ceil(h))
            topY += ceil(h) + 8
        }
    }
}
```

```swift [SnapKit + UILayoutGuide]
import SnapKit

@MainActor
final class LiveRoomSnapKitLayout: StageLayout {
    func prepare(in ctx: StageLayoutContext<RoomState>) {
        let content = ctx.guide(for: .content) // UILayoutGuide: zero extra UIView
        content.snp.remakeConstraints { make in
            make.top.equalTo(ctx.canvas.layoutMarginsGuide).offset(6)
            make.leading.trailing.equalTo(ctx.canvas.layoutMarginsGuide).inset(14)
            make.bottom.equalTo(ctx.canvas.layoutMarginsGuide).inset(8)
        }
    }

    func update(in ctx: StageLayoutContext<RoomState>) {
        let content = ctx.guide(for: .content)
        ctx.view(for: RoomComponent.self)?.snp.remakeConstraints { make in
            make.edges.equalTo(ctx.canvas)
        }
        ctx.view(for: HeaderComponent.self)?.snp.remakeConstraints { make in
            make.top.leading.trailing.equalTo(content)
        }
    }

    func teardown(in ctx: StageLayoutContext<RoomState>) {
        ctx.guide(for: .content).snp.removeConstraints()
        for id in ctx.componentIDs {
            ctx.view(for: id)?.snp.removeConstraints()
        }
    }
}
```

:::

## Hot-Swapping Layouts at Runtime

Replacing `canvas.layout` tears down the previous layout, prepares the new one, and reapplies it to all currently mounted views with **100% component and view reuse**:

```swift
canvas.layout = isLandscape ? LandscapeRoomLayout() : LiveRoomFrameLayout()
```

## Business-Data-Driven Layout

`StageLayoutContext` gives layouts two clean channels to react to business data:

1. **`context.state`**: Updated automatically on every `runtime.apply(_:session:)`. Read `ctx.state` inside `update(in:)` or `layoutSubviews(in:)` to reposition views or apply decoded server JSON specs.
2. **`context.dataBoard`**: Subscribe inside `prepare(in:)` for high-frequency local signals (keyboard offset, clean-screen mode, drag position) without triggering a full `runtime.apply`.

## External Containers (React Native / Placeholders)

To mount a component inside an external placeholder view while preserving runtime reuse and lifecycle callbacks:

```swift
canvas.registerExternalContainer(rnSlotView, for: DynamicWidgetComponent.self)
```
