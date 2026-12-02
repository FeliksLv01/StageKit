# 可插拔布局

`StageKit` 将「组件生命周期管理」与「布局引擎」彻底解耦。`StageCanvas` 仅负责按 z-order 扁平挂载所有活跃组件视图，具体排版交给独立的 `StageLayout`。

## `StageLayout` 协议

4 个方法均有默认空实现，按所选布局范式按需覆写：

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

## Frame 与 SnapKit 写法对比

::: code-group

```swift [纯 Frame（画布零约束）]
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
        let content = ctx.guide(for: .content) // UILayoutGuide：零额外 UIView，天然点击穿透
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

## 运行期热切换布局

直接给 `canvas.layout` 赋新实例，框架会自动清理旧布局、初始化新布局并重新排版，**所有组件实例与 `UIView` 100% 复用**：

```swift
canvas.layout = isLandscape ? LandscapeRoomLayout() : LiveRoomFrameLayout()
```

## 基于业务数据动态调整布局

`StageLayoutContext` 提供两条数据通道：

1. **`context.state`**：每次 `runtime.apply(_:session:)` 后自动同步。在 `update(in:)` 或 `layoutSubviews(in:)` 中直接按业务状态或服务端解码的 JSON 规格排版。
2. **`context.dataBoard`**：在 `prepare(in:)` 中订阅键盘高度、清屏态、拖拽坐标等高频局部信号，无需走全量 `runtime.apply`。

## 外部占位容器（如 React Native）

需要将某个组件挂载到外部占位容器（同时保留复用与生命周期）时：

```swift
canvas.registerExternalContainer(rnSlotView, for: DynamicWidgetComponent.self)
```
