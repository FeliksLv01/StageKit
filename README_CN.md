# PageComponentKit

[![Swift](https://img.shields.io/badge/Swift-6.4-orange.svg?style=flat-square)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2017%2B%20%7C%20macOS%2014%2B-blue.svg?style=flat-square)](https://developer.apple.com)
[![License](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

[English](README.md) | **中文**

一套基于 Swift 宏的高性能 UIKit 页面组件化框架——内置 **O(N) 扁平纯 Frame 声明式布局引擎**、**按 ID 跨会话复用组件与视图**，以及 **基于协议的作用域依赖注入**。

---

## 核心特性

- **零 `UIStackView` / 全局 Auto Layout 开销**：`PageVStack`、`PageHStack`、`PageZStack`、`PageSpacer` 都是纯值类型布局节点，不创建任何中间容器视图。`PageLayoutEngine` 通过一次 O(N) 两阶段求解（`measure` → `place`）直接给扁平画布 `PageCanvasView` 上的组件视图赋 `frame`。
- **本地 DSL 与动态 JSON 同一套模型**：`PageLayoutNode` 原生遵循 `Codable`（通过 `PageLength` 安全序列化 `.infinity`）。本地 `@PageLayoutBuilder`（支持 `if` / `else` / `switch` / `for`）、服务端 JSON 下发与 AI 生成布局完全共用同一套树结构。
- **按 ID 复用，无惧结构变化**：组件复用基于 `PageComponentID` 而非树位置。条件分支切换或组件移动位置时，原有组件实例与 `UIView` 直接复用，仅更新 `frame` 和状态。
- **编译期宏校验 + 作用域 Service DI**：通过 `@PageInjected` 声明依赖，`@PageComponent` 在编译期收集依赖清单，`PageRuntime` 在应用布局前校验注册完整性并按 `.unique` / `.shared` / `.cached` 作用域自动启停。

---

## 架构总览

```mermaid
flowchart LR
    State["页面状态 + SessionID"] --> Def["PageDefinition.layout(for:)"]
    Def --> Tree["PageLayoutNode (DSL / JSON)"]
    Tree --> Runtime["PageRuntime\n(Diff · 组件复用 · Service 作用域)"]
    Runtime --> Canvas["PageCanvasView / PageHostingViewController"]
    Canvas --> Engine["PageLayoutEngine\n(O(N) Measure -> Place)"]
    Engine --> Views["扁平 UIView 子视图\n(直接赋值 CGRect)"]
```

| 职责 | 对应类型 |
| :--- | :--- |
| 组件生命周期、状态绑定与懒加载视图 | `PageComponent`、`@PageComponent` |
| 页面组件注册、Service 注册与布局声明 | `PageDefinition`、`PageComponentRegistry` |
| 纯值类型、可序列化的声明式布局树 | `PageLayoutNode`、`@PageLayoutBuilder` |
| O(N) 两阶段纯 Frame 布局求解器 | `PageLayoutEngine`、`PageProposedSize` |
| 扁平 UIKit 画布与自动 VC 生命周期托管 | `PageCanvasView`、`PageHostingViewController` |
| 会话级共享能力与宏依赖注入 | `PageService`、`PageServices`、`@PageInjected` |
| 布局对比、组件复用与会话管理 | `PageRuntime` |

---

## 环境要求

| 依赖 | 最低版本 |
| :--- | :--- |
| Swift | 6.4（Xcode 27+） |
| iOS | 17.0+ |
| macOS | 14.0+ |

---

## 安装

通过 Swift Package Manager 在 `Package.swift` 中引入：

```swift
dependencies: [
    .package(url: "https://github.com/your-org/SwiftPageArchitecture.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["PageComponentKit"],
        swiftSettings: [.defaultIsolation(MainActor.self)]
    )
]
```

> **提示**：如果业务 target 未开启 `.defaultIsolation(MainActor.self)`，请在组件和页面定义上显式标注 `@MainActor`。

---

## 快速开始

```swift
import PageComponentKit
import UIKit

struct RoomState {
    let title: String
    let isLinked: Bool
}

@PageComponent
final class RoomTitleComponent {
    private lazy var label = UILabel()

    func update(_ state: RoomState) {
        label.text = state.title
    }

    func makeView() -> UILabel { label }
}

@PageComponent
final class MicPanelComponent {
    typealias State = RoomState

    private lazy var label: UILabel = {
        let label = UILabel()
        label.text = "连麦中"
        return label
    }()

    func makeView() -> UILabel { label }
}

struct RoomPage: PageDefinition {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
    }

    @PageLayoutBuilder
    static func layout(for state: RoomState) -> PageLayoutNode {
        PageVStack(alignment: .leading, spacing: 8) {
            RoomTitleComponent.node()
            if state.isLinked {
                MicPanelComponent.node()
            }
        }
        .padding(16)
        .safeArea()
    }
}

// 零生命周期样板接入：
let runtime = try PageRuntime(RoomPage())
let viewController = PageHostingViewController(runtime: runtime)
try runtime.apply(RoomState(title: "晚间直播", isLinked: true), session: "room-1")
```

- `@PageComponent` 会自动去掉类名末尾的 `Component` 并转为短横线 ID（如 `RoomTitleComponent.id == "room-title"`），也可显式指定 `@PageComponent("room.title")`。
- `registerComponents(in:)` 支持条件注册（`if` / `#if DEBUG` / 灰度开关）以及按业务模块扩展 `PageComponentRegistry`，不会随组件数量膨胀。
- `PageHostingViewController` 自动转发 `viewWillAppear` / `viewDidAppear` / `viewWillDisappear` / `viewDidDisappear`，无需手写透传代码。

---

## 扁平纯 Frame 布局引擎

`PageLayoutEngine` 不依赖 `UIStackView` 和全局 Auto Layout，在 `layoutSubviews` 中做两遍线性遍历：

1. **Measure（测量）**：自顶向下传入 `PageProposedSize`，自底向上缓存 `MeasuredNode` 尺寸，每个叶子组件单次布局**最多测量一次**。
   - 视图可遵循 `PageSizeFitting` 实现自定义 O(1) 测量。
   - 内部使用了 Auto Layout 的组件视图会自动回退到局部 `systemLayoutSizeFitting`，不参与全局页面约束求解。
   - 普通 UIKit 控件（`UILabel`、`UIButton` 等）直接使用 `sizeThatFits`。
2. **Place（定位）**：基于缓存尺寸计算像素对齐的 `CGRect`，直接赋值给 `PageCanvasView` 的扁平子视图，声明顺序即 z-order。

### 支持的布局原语与修饰符

- **容器**：`PageVStack(alignment:spacing:)`、`PageHStack(alignment:spacing:)`、`PageZStack(alignment:)`、`PageSpacer(minLength:)`
- **修饰符**：`.padding(...)`、`.frame(width:height:relativeWidth:relativeHeight:minWidth:maxWidth:minHeight:maxHeight:aspectRatio:alignment:)`、`.fill(alignment:)`、`.offset(x:y:)`、`.safeArea(_:)`、`.layoutPriority(_:)`
- **条件语句**：`@PageLayoutBuilder` 原生支持 `if`、`if-else`、`switch`、`for`，空分支自动忽略且不占间距。
- **动态 JSON 布局**：任何 `PageLayoutNode` 均可直接通过 `JSONEncoder` / `JSONDecoder` 编解码（完整示例见 [DynamicLayout.swift](Demo/Sources/LiveRoom/Layout/DynamicLayout.swift)）。
- **外部容器逃生舱（如 RN 占位容器）**：调用 `canvas.registerExternalContainer(containerView, for: MyComponent.self)` 即可将指定组件挂载到外部容器，同时保留完整的复用和生命周期管理。

---

## 作用域 Service 注入

```swift
@MainActor
protocol RoomGifting: AnyObject {
    func send(_ gift: RoomGift)
}

extension PageServices {
    var roomGifting: PageServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { RoomGiftService() }.scope(.shared)
    }
}

@PageComponent
final class GiftButtonComponent {
    typealias State = RoomState
    @PageInjected(\.roomGifting) private var gifts
    private lazy var button = UIButton()

    func makeView() -> UIButton { button }
}
```

| Scope | 共享与停止时机 | 直播间示例 |
| :--- | :--- | :--- |
| `.unique` | 每个注入属性在一次组件绑定期间独享实例，解绑即停止。 | 预览入口倒计时 |
| `.shared`（默认） | 当前会话内共享，最后一个声明该依赖的组件卸载后停止。 | 送礼事件流 |
| `.cached` | 当前会话内持续保留，直到切换会话或调用 `runtime.close()`。 | 播放器与模拟 IM 服务 |

---

## 运行 LiveRoomDemo

打开 [Demo/LiveRoomDemo.xcodeproj](Demo/LiveRoomDemo.xcodeproj)，选择 `LiveRoomDemo` 和 iPhone 模拟器运行，点击底部 **「直播」** Tab：

- **预览进房无缝衔接**：预览页与全屏页共享同一个 `PageRuntime`，舞台组件与播放器无缝接续。
- **上下滑切房**：视频房 / 语音房 / 派对房通过条件语句切换布局和底栏，组件实例跨房复用。
- **动态 JSON 布局**：在「更多 → 启用 DynamicLayout」中演示直接解码 `PageLayoutNode` JSON 树来调整麦位、动态增删浮层并实时改变浮层位置与尺寸。

---

## 运行测试

```sh
swift test
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
