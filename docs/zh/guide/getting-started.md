# 快速开始

几分钟内搭建一个解耦、扁平的高性能 UIKit 组件化页面。

## 环境要求

| 依赖 | 最低版本 |
| :--- | :--- |
| Swift | 6.2+ |
| iOS | 15.0+ |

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

::: tip MainActor 隔离
如果业务 target 未开启 `.defaultIsolation(MainActor.self)`，在组件和 `Stage` 定义上显式标注 `@MainActor` 即可。
:::

## 1. 定义组件

使用 `@Component` 宏标注组件类，编译期自动生成 `Component` 协议遵循、短横线 `ComponentID`（如 `RoomTitleComponent` → `"room-title"`）和 `@Injected` 依赖清单。

直接声明 `lazy var view = ...` 暴露根视图，无需手写 `makeView()`——`StageRuntime` 只在挂载时才读取 `view`，保持完整懒加载。

```swift
import Combine
import StageKit
import UIKit

extension StoreKey where Value == String {
    static let roomTitle = StoreKey("room.title")
}

extension StoreKey where Value == Bool {
    static let isLinked = StoreKey("room.isLinked")
}

@Component
final class RoomTitleComponent {
    lazy var view = UILabel()
    private var cancellables: Set<AnyCancellable> = []

    func bind(_ context: Context) {
        context.store.subscribe(to: .roomTitle, replayCached: true) { [weak self] title in
            self?.view.text = title
        }.store(in: &cancellables)
    }

    func unbind() { cancellables.removeAll() }
}

@Component
final class MicPanelComponent {
    lazy var view: UILabel = {
        let label = UILabel()
        label.text = "连麦中"
        return label
    }()

    static func isActive(in store: Store) -> Bool {
        store[.isLinked] == true
    }
}
```

当 `isActive(in:)` 返回 `false` 时，`StageRuntime` **连组件实例都不会创建**。

## 2. 在 Stage 中注册组件

`registerComponents(in:)` 支持条件注册（`if`、`#if DEBUG`、灰度开关）及按业务模块扩展 `ComponentRegistry`，不会随业务增多而膨胀：

```swift
struct RoomStage: Stage {
    typealias Content = UIView

    func registerComponents(in registry: Registry) {
        registry.register(RoomTitleComponent.self)
        registry.register(MicPanelComponent.self)
        #if DEBUG
        registry.register(DebugOverlayComponent.self)
        #endif
    }
}
```

## 3. 挂载可插拔布局与宿主

```swift
let runtime = try StageRuntime(RoomStage())
let vc = StageViewController(runtime: runtime, layout: RoomFrameLayout())
try runtime.enter(session: "room-1") { store in
    store[.roomTitle] = "晚间直播"
    store[.isLinked] = true
}
```

`StageViewController` 会自动向所有已挂载组件转发 `viewWillAppear` / `viewDidAppear` / `viewWillDisappear` / `viewDidDisappear`。
