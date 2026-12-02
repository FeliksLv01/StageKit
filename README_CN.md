# StageKit

[![Swift](https://img.shields.io/badge/Swift-6.4-orange.svg?style=flat-square)](https://swift.org)
[![Platforms](https://img.shields.io/badge/Platforms-iOS%2017%2B%20%7C%20macOS%2014%2B-blue.svg?style=flat-square)](https://developer.apple.com)
[![License](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

[English](README.md) | **中文**

一套基于 Swift 宏的高性能 **无限流与多层舞台组件容器框架**——专为直播间、短视频流、语音房及复杂互动播放场景设计。

---

## 核心特性

- **O(N) 扁平纯 Frame 布局引擎（`LayoutEngine`）**：`VStack`、`HStack`、`ZStack`、`Spacer` 均为纯值类型节点，零 `UIStackView`、零全局 Auto Layout 约束求解，所有组件视图平铺在 `StageCanvas` 上。
- **组件自声明 + 骨架锚点解耦（`Anchor`）**：VC 和布局骨架只需声明语义锚点（`stage`、`topBar`、`bottomBar`、`trailingOverlay`），无需 import 任何具体业务组件；各组件通过 `layoutContribution(for:)` 自声明挂载点、顺序、可见性与尺寸，同时支持独立布局类或服务端 `Codable` JSON 树无缝覆盖。
- **强类型 `DataBoard` & 组件协议通信**：支持可选缓存的响应式 KV 总线 + 零 runtime 魔法的 `context.component(conformingTo:)` / `components(conformingTo:)`，彻底消除 VC 与组件 View 之间的回调胶水。
- **编译期宏校验 + 4 档作用域 DI**：支持 `@Injected`（非空为强依赖、可空类型为弱依赖）、Service 间工厂依赖注入（`register { resolver in ... }`）与 `.unique` / `.shared` / `.cached` / `.runtime` 四档生命周期。
- **无限流可见性状态机 & 资源交接池**：内置 `Visibility`（`.offScreen` / `.onScreen` / `.willCenter` / `.centered`）与带 TTL 自动回收的 `HandoffPool`，支持预览流 → 全屏房无缝移交播放器。

---

## 架构总览

```mermaid
flowchart LR
    State["状态 + SessionID"] --> Skeleton["Stage.layout(for:)\n(骨架锚点或 JSON)"]
    Skeleton --> Resolve["锚点展开\n(收集组件自声明)"]
    Resolve --> Runtime["StageRuntime\n(复用 · 作用域 DI · DataBoard · 可见性)"]
    Runtime --> Canvas["StageCanvas / StageViewController"]
    Canvas --> Engine["LayoutEngine\n(O(N) Measure -> Place)"]
    Engine --> Views["扁平 UIView 子视图\n(直接赋值 CGRect)"]
```

| 职责 | 对应类型 |
| :--- | :--- |
| 组件生命周期、自声明布局与懒加载视图 | `Component`、`@Component`、`LayoutContribution` |
| 舞台组件注册、Service 注册与骨架/动态布局 | `Stage`、`ComponentRegistry` |
| 纯值类型、可序列化的声明式布局树与锚点 | `LayoutNode`、`@LayoutBuilder`、`Anchor` |
| O(N) 两阶段纯 Frame 布局求解器 | `LayoutEngine`、`ProposedSize` |
| 扁平 UIKit 画布与自动 VC 生命周期托管 | `StageCanvas`、`StageViewController` |
| 强类型响应式 KV 总线与 TTL 资源交接池 | `DataBoard`、`DataKey`、`HandoffPool` |
| 作用域 Service、Service 间依赖与属性注入 | `Service`、`Services`、`@Injected` |
| 布局 Diff、组件复用、可见性与会话编排 | `StageRuntime`、`Visibility` |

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
    .package(url: "https://github.com/FeliksLv01/PageComponentKit.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["StageKit"],
        swiftSettings: [.defaultIsolation(MainActor.self)]
    )
]
```

> **提示**：如果业务 target 未开启 `.defaultIsolation(MainActor.self)`，请在组件和舞台定义上显式标注 `@MainActor`。

---

## 快速开始

```swift
import StageKit
import UIKit

struct RoomState {
    let title: String
    let isLinked: Bool
}

extension AnchorID {
    static let content: AnchorID = "content"
}

@Component
final class RoomTitleComponent {
    private lazy var label = UILabel()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        LayoutContribution(in: .content, order: 0, node: node())
    }

    func update(_ state: RoomState) {
        label.text = state.title
    }

    func makeView() -> UILabel { label }
}

@Component
final class MicPanelComponent {
    typealias State = RoomState

    private lazy var label: UILabel = {
        let label = UILabel()
        label.text = "连麦中"
        return label
    }()

    static func layoutContribution(for state: RoomState) -> LayoutContribution? {
        guard state.isLinked else { return nil }
        return LayoutContribution(in: .content, order: 1, node: node())
    }

    func makeView() -> UILabel { label }
}

struct RoomStage: Stage {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
    }

    static func layout(for state: RoomState) -> LayoutNode {
        Anchor(.content, layout: .vStack(alignment: .leading, spacing: 8))
            .padding(16)
            .safeArea()
    }
}

// 零生命周期样板接入：
let runtime = try StageRuntime(RoomStage())
let viewController = StageViewController(runtime: runtime)
try runtime.apply(RoomState(title: "晚间直播", isLinked: true), session: "room-1")
```

- `registerComponents(in:)` 支持条件注册（`if` / `#if DEBUG` / 灰度开关）及按业务模块扩展 `ComponentRegistry`，不会随组件增多膨胀。
- `layoutContribution(for:)` 返回 `nil` 时，组件**连实例都不会创建**。
- 当 `layout(for:)` 返回显式 `LayoutNode` 树（本地 DSL 或服务端 JSON 解码）时，会自动覆盖组件自声明。

---

## 作用域 Service 注入与 DataBoard

```swift
@MainActor
protocol RoomGifting: AnyObject {
    func send(_ gift: RoomGift)
}

extension Services {
    var roomGifting: ServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { resolver in
            RoomGiftService(messages: resolver.service(\.roomMessages))
        }.scope(.shared)
    }
}
```

| Scope | 共享与停止时机 | 直播间示例 |
| :--- | :--- | :--- |
| `.unique` | 每个注入属性在一次组件绑定期间独享实例，解绑即停止。 | 预览入口倒计时 |
| `.shared`（默认） | 当前会话内共享，最后一个声明该依赖的组件卸载后停止。 | 送礼事件流 |
| `.cached` | 当前会话内持续保留，直到切换会话或调用 `runtime.close()`。 | 房间聊天室服务 |
| `.runtime` | 跨会话持续存活，直到整个 `StageRuntime.close()`。 | 播放器池 / IM 长连接 |

- `@Injected` **默认懒加载（Lazy）**：组件 `init()` 和 `bind(_:)` 时不创建实例，仅在首次读取该属性时触发创建并调用 `start(in:)`。
- 属性声明为可空类型（如 `@Injected(\.analytics) private var analytics: (any Analytics)?` 或 `@Injected private var analytics: (any Analytics)?`）即自动作为可选依赖，未注册时安全返回 `nil`。
- **与 [Factory](https://github.com/hmlongco/Factory) 共存**：`Factory` 适合管理 App 级全局依赖，`StageKit` 专注管理会话/组件作用域服务。推荐在 `autoRegister(in:)` 中桥接全局依赖（业务组件无需 `import Factory`）；若同一文件同时引入两者，使用 `@Factory.Injected` 与 `@StageKit.Injected` 区分即可（`@Component` 宏会自动忽略非 `StageKit` 属性）。
- 使用 `context.dataBoard.send(true, for: .liveShouldMute, cache: true)` 和 `context.dataBoard.subscribe(to: .liveShouldMute)` 做强类型响应式组件通信。
- 使用 `context.component(conformingTo: (any SomeProtocol).self)` 做零 runtime 魔法的组件间协议查找。

---

## 运行 LiveRoomDemo

打开 [Demo/LiveRoomDemo.xcodeproj](Demo/LiveRoomDemo.xcodeproj)，选择 `LiveRoomDemo` 和 iPhone 模拟器运行，点击底部 **「直播」** Tab：

- **零组件硬编码骨架**：[LiveRoomDefinition.swift](Demo/Sources/LiveRoom/Layout/LiveRoomDefinition.swift) 仅声明 6 个语义 `Anchor`，各组件在自身文件中自声明布局。
- **预览进房无缝衔接**：预览页与全屏页共享同一个 `StageRuntime`，舞台组件与播放器无缝接续。
- **动态 JSON 布局**：在「更多 → 启用 DynamicLayout」中直接解码 `LayoutNode` JSON 树覆盖骨架，动态调整麦位并移位缩放浮层。

---

## 运行测试

```sh
swift test
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
