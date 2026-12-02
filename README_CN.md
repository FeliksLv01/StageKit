# StageKit

[![Swift](https://img.shields.io/badge/Swift-6.2%2B-orange.svg?style=flat-square)](https://swift.org)
[![Platform](https://img.shields.io/badge/Platform-iOS%2015%2B-blue.svg?style=flat-square)](https://developer.apple.com)
[![Docs](https://img.shields.io/badge/Docs-VitePress-purple.svg?style=flat-square)](https://felikslv01.github.io/StageKit/zh/)
[![License](https://img.shields.io/badge/License-MIT-green.svg?style=flat-square)](LICENSE)

[English](README.md) | **中文** | [完整文档站](https://felikslv01.github.io/StageKit/zh/)

一套基于 Swift 宏的高性能 **UIKit 组件化与无限流容器框架**——专为直播间、短视频流、语音房等高频交互场景设计。

---

## 核心特性

- **可插拔 `StageLayout`（不绑死布局引擎）**：`StageCanvas` 将所有活跃组件视图按 z-order 平铺挂载，排版职责完全抽离给独立的 `StageLayout`。可自由选择 **扁平原生 `UILayoutGuide` + Auto Layout / SnapKit**（多行文本自动换行重排、`keyboardLayoutGuide`、RTL、跨组件相对约束原生全支持），或 **纯 `CGRect` Frame / PinLayout / Yoga**——零 `UIStackView`、零隐式包装 View。
- **业务数据驱动 & 运行期热切换**：`StageLayoutContext` 同时提供 `state`（随 `runtime.apply` 更新）与 `dataBoard`（订阅键盘高度、清屏态、动态 JSON 等高频局部信号）；运行期直接替换 `canvas.layout` 即可切换横竖屏或动态布局，所有组件实例与 `UIView` 100% 复用。
- **强类型 `DataBoard` & 组件协议通信**：支持可选缓存的响应式 KV 总线 + 零 runtime 魔法的 `context.component(conformingTo:)` / `components(conformingTo:)`，彻底消除 VC 与组件 View 之间的回调胶水。
- **默认懒加载、编译期校验的 4 档作用域 DI**：`@Injected` 默认懒加载（非空为强依赖、可空类型为弱依赖），支持 Service 间工厂依赖注入（`register { resolver in ... }`）与 `.unique` / `.shared` / `.cached` / `.runtime` 四档生命周期。
- **无限流可见性状态机 & 资源交接池**：内置 `Visibility`（`.offScreen` / `.onScreen` / `.willCenter` / `.centered`）与带 TTL 自动回收的 `HandoffPool`，支持预览流 → 全屏房无缝移交播放器。

---

## 架构总览

```mermaid
flowchart LR
    State["状态 + SessionID"] --> Stage["Stage\n(组件注册与按需激活)"]
    Stage --> Runtime["StageRuntime\n(复用 · 作用域 DI · DataBoard · 可见性)"]
    Runtime --> Canvas["StageCanvas / StageViewController\n(扁平 UIView 子视图)"]
    Canvas --> Layout["StageLayout\n(Auto Layout / SnapKit / 纯 Frame / Yoga)"]
```

| 职责 | 对应类型 |
| :--- | :--- |
| 组件生命周期、自声明激活与懒加载视图 | `Component`、`@Component` |
| 组件注册、Service 注册与可选 z-order 选择器 | `Stage`、`ComponentRegistry`、`@ComponentListBuilder` |
| 可插拔布局策略与 `UILayoutGuide` 上下文 | `StageLayout`、`StageLayoutContext`、`AnchorID` |
| 扁平 UIKit 画布与自动 VC 生命周期托管 | `StageCanvas`、`StageViewController` |
| 强类型响应式 KV 总线与 TTL 资源交接池 | `DataBoard`、`DataKey`、`DataSubscription`、`HandoffPool` |
| 作用域 Service、Service 间依赖与懒加载注入 | `Service`、`Services`、`@Injected` |
| Diff、组件复用、可见性与会话编排 | `StageRuntime`、`Visibility` |

---

## 环境要求

| 依赖 | 最低版本 |
| :--- | :--- |
| Swift | 6.2+ |
| iOS | 15.0+ |

---

## 安装

通过 Swift Package Manager 在 `Package.swift` 中引入：

```swift
dependencies: [
    .package(url: "https://github.com/FeliksLv01/StageKit.git", from: "1.0.0")
],
targets: [
    .target(
        name: "YourApp",
        dependencies: ["StageKit"],
        swiftSettings: [.defaultIsolation(MainActor.self)]
    )
]
```

> **提示**：如果业务 target 未开启 `.defaultIsolation(MainActor.self)`，请在组件和 `Stage` 定义上显式标注 `@MainActor`。

---

## 快速开始

```swift
import StageKit
import UIKit

struct RoomState {
    let title: String
    let isLinked: Bool
}

@Component
final class RoomTitleComponent {
    lazy var view = UILabel()

    func update(_ state: RoomState) {
        view.text = state.title
    }
}

@Component
final class MicPanelComponent {
    typealias State = RoomState
    lazy var view = UILabel()

    static func isActive(for state: RoomState) -> Bool {
        state.isLinked
    }
}

struct RoomStage: Stage {
    typealias State = RoomState
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
    }
}

final class RoomLayout: StageLayout {
    private var rules: [NSLayoutConstraint] = []

    func update(in ctx: StageLayoutContext<RoomState>) {
        NSLayoutConstraint.deactivate(rules)
        rules.removeAll()
        let safe = ctx.canvas.safeAreaLayoutGuide
        if let title = ctx.view(for: RoomTitleComponent.self) {
            title.translatesAutoresizingMaskIntoConstraints = false
            rules += [
                title.topAnchor.constraint(equalTo: safe.topAnchor, constant: 16),
                title.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
                title.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            ]
        }
        if let mic = ctx.view(for: MicPanelComponent.self), let title = ctx.view(for: RoomTitleComponent.self) {
            mic.translatesAutoresizingMaskIntoConstraints = false
            rules += [
                mic.topAnchor.constraint(equalTo: title.bottomAnchor, constant: 8),
                mic.leadingAnchor.constraint(equalTo: title.leadingAnchor),
                mic.trailingAnchor.constraint(equalTo: title.trailingAnchor),
            ]
        }
        NSLayoutConstraint.activate(rules)
    }

    func teardown(in ctx: StageLayoutContext<RoomState>) {
        NSLayoutConstraint.deactivate(rules)
        rules.removeAll()
    }
}

// 零生命周期样板接入：
let runtime = try StageRuntime(RoomStage())
let viewController = StageViewController(runtime: runtime, layout: RoomLayout())
try runtime.apply(RoomState(title: "晚间直播", isLinked: true), session: "room-1")
```

- 偏好纯 Frame / PinLayout / Yoga？只需在 `StageLayout` 中实现 `layoutSubviews(in:)` 即可，零约束开销。
- `registerComponents(in:)` 支持条件注册（`if` / `#if DEBUG` / 灰度开关）及按业务模块扩展 `ComponentRegistry`。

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
- 属性声明为可空类型（如 `@Injected(\.analytics) private var analytics: (any Analytics)?`）即自动作为可选依赖，未注册时安全返回 `nil`。
- **与 [Factory](https://github.com/hmlongco/Factory) 共存**：推荐在 `autoRegister(in:)` 中桥接 App 级依赖（业务组件无需 `import Factory`）；同文件引入时用 `@Factory.Injected` 与 `@StageKit.Injected` 区分即可。
- 使用 `context.dataBoard.send(true, for: .liveShouldMute, cache: true)` 和 `context.component(conformingTo:)` 做解耦通信。

---

## 运行 LiveRoomDemo

<table>
  <tr>
    <th align="center">直播预览页（倒计时）</th>
    <th align="center">预览 → 全屏无缝转场</th>
    <th align="center">正式全屏直播间</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/public/images/demo-preview.png" alt="直播预览页" width="240" /></td>
    <td align="center"><img src="docs/public/images/demo-flow.gif" alt="预览进房转场" width="240" /></td>
    <td align="center"><img src="docs/public/images/demo-fullscreen.png" alt="正式全屏直播间" width="240" /></td>
  </tr>
</table>

打开 [Demo/LiveRoomDemo.xcodeproj](Demo/LiveRoomDemo.xcodeproj)，选择 `LiveRoomDemo` 和 iPhone 模拟器运行，点击底部 **「直播」** Tab：

- **双套可插拔布局（Frame & SnapKit 运行期热切换）**：[RoomLayoutInfo.swift](Demo/Sources/LiveRoom/Layout/RoomLayoutInfo.swift) 同时提供默认纯 Frame 布局 `LiveRoomFrameLayout`（画布零约束）与 `LiveRoomSnapKitLayout`（扁平 `UILayoutGuide` + SnapKit），可在「更多」菜单中运行期一键热切换，所有组件视图 100% 复用。
- **预览进房无缝衔接**：预览页与全屏页共享同一个 `StageRuntime`，画面组件与播放器无缝接续。
- **业务数据驱动动态布局**：在「更多 → 启用 DynamicLayout」中直接解码 JSON 布局规格，实时调整麦位并动态增删、移位、缩放浮层。

---

## 运行测试

```sh
swift test
```

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
