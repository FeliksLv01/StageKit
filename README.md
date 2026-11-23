# PageComponentKit

一套基于 Swift 和宏的页面组件化方案。页面由独立的组件构成，布局决定本次显示哪些组件、放在哪个区域，Service 提供组件需要共享的能力。运行时负责装配组件、复用视图和管理会话生命周期。

以直播间为例，预览页和全屏页都用得到主播信息、舞台和评论，但正式房间才需要互动底栏。一个全屏页面里，视频房连麦时才出现麦位，语音房一直显示麦位，派对房又可以把麦位放到舞台上方。房型或业务状态变化时，页面重新提交一份布局。仍在布局里的组件继续使用原有实例。

## 页面怎么组成

| 职责 | 对应类型 |
| --- | --- |
| 提供视图、绑定业务上下文、处理状态更新 | `PageComponent` |
| 声明可用组件、Service 及每种页面状态的布局 | `PageDefinition` |
| 表示组件所在区域和区域内的顺序 | `PagePlacement` |
| 提供播放、计时、事件流等会话能力 | `PageService` |
| 对比新旧布局，装配组件和 Service | `PageRuntime` |

`@PageComponent` 生成协议遵循、组件 ID 和 Service 依赖声明。`@PageManifest` 生成页面协议遵循和组件注册，编译器检查各组件的状态类型和内容类型是否匹配。布局可以由本地代码生成，也可以由业务层把 JSON 转成 `PagePlacement`。

`@PageComponent("mic-panel")` 里的 `"mic-panel"` 是业务给麦位组件选的稳定 ID。运行时用组件 ID 匹配布局和注册表。本地布局直接引用 `MicPanelComponent.id`，Demo 的动态布局 JSON 则使用对应的字符串。

宿主通过 `runtime.view(for: MicPanelComponent.id)` 获取已装配的视图，再根据 `Region` 和顺序挂到对应区域。UIKit Demo 的 [RoomCanvas](Demo/Sources/LiveRoom/UI/RoomCanvas.swift) 展示了多区域挂载。

## 快速开始

将仓库添加为 Swift Package，选择库产品 `PageComponentKit`。本地开发可以直接添加仓库根目录。需要 Swift 6.4，库支持 iOS 17+ 和 macOS 14+，UIKit 示例运行在 iOS。

示例沿用 Demo 的 target 设置，将 Xcode 的 `SWIFT_DEFAULT_ACTOR_ISOLATION` 设为 `MainActor`。如果业务 target 用 SwiftPM 管理，可以在 target 的 `swiftSettings` 里添加 `.defaultIsolation(MainActor.self)`。

下面的页面始终显示标题，连麦时在同一个区域插入麦位。宿主持有一份 `PageRuntime<RoomPage>`，状态变化时调用 `renderRoom`。

```swift
import PageComponentKit
import UIKit

struct RoomState {
    let title: String
    let isLinked: Bool
}

nonisolated enum RoomRegion: Hashable {
    case content
}

@PageComponent("room-title")
final class RoomTitleComponent {
    private lazy var label = UILabel()

    func update(_ state: RoomState) {
        label.text = state.title
    }

    func makeView() -> UIView { label }
}

@PageComponent("mic-panel")
final class MicPanelComponent {
    typealias State = RoomState

    private lazy var label = {
        let label = UILabel()
        label.text = "连麦中"
        return label
    }()

    func makeView() -> UIView { label }
}

@PageManifest(RoomTitleComponent.self, MicPanelComponent.self)
struct RoomPage {
    typealias State = RoomState
    typealias Region = RoomRegion
    typealias Content = UIView

    static func layout(for state: RoomState) -> [PagePlacement<Region>] {
        var placements: [PagePlacement<Region>] = [
            .init(RoomTitleComponent.id, in: .content)
        ]
        if state.isLinked {
            placements.append(.init(MicPanelComponent.id, in: .content))
        }
        return placements
    }
}

func renderRoom(
    _ state: RoomState,
    session: PageSessionID,
    runtime: PageRuntime<RoomPage>,
    in stack: UIStackView
) throws {
    try runtime.apply(state, session: session)

    let views = runtime.placements.compactMap { runtime.view(for: $0.component) }
    for view in stack.arrangedSubviews where !views.contains(view) {
        view.removeFromSuperview()
    }
    for (index, view) in views.enumerated() {
        if stack.arrangedSubviews.indices.contains(index),
           stack.arrangedSubviews[index] === view {
            continue
        }
        stack.removeArrangedSubview(view)
        stack.insertArrangedSubview(view, at: index)
    }
}
```

默认隔离由 target 提供，宏负责生成协议遵循。使用默认非隔离的 target 时，可在组件和页面定义上显式标注 `@MainActor`。

## 组件和 Service 何时复用

- **同一个会话内更新布局**。同 ID 的组件及其视图继续使用，运行时调用 `update`。新出现的组件执行 `bind`，移除的组件执行 `unbind`。
- **切换会话**。例如全屏页从 A 房滑到 B 房，同 ID 的组件和视图仍可保留。运行时先解绑旧会话，再用新状态和新 Service 重新执行 `bind`。
- **关闭页面**。宿主调用 `runtime.close()`，释放组件并停止当前 Service。

Service 按类型注册和查询。组件通过 `@PageComponent(..., services: [...])` 声明依赖，在 `bind` 里用 `context.service(RoomGiftService.self)` 获取。业务层可以用 `runtime.service(RoomGiftService.self)` 拿到当前会话的实例。`.whileUsed` 在最后一个使用者移除后停止，`.session` 运行到会话切换或关闭。

Service 可以暴露 Combine Publisher。例如 [RoomGiftService](Demo/Sources/LiveRoom/Services/RoomGiftService.swift) 发布送礼事件，礼物组件订阅后播放动效，业务层订阅后将同一事件写入评论。

## 运行 UIKit Demo

打开 [LiveRoomDemo.xcodeproj](Demo/LiveRoomDemo.xcodeproj)，选择 `LiveRoomDemo` 和 iPhone 模拟器运行，再点底部「直播」。

- **预览进房**。停留 5 秒自动进入全屏，同一个播放器和媒体项继续播放。
- **上下滑切房**。三个房型使用各自的布局、底栏和测试视频。在「更多 → 查看复用状态」里可以对照舞台组件、播放器和媒体项的 ID。
- **动态布局**。在「更多 → 启用 DynamicLayout」里演示用 JSON 调整麦位、装卸浮层以及改变浮层的位置和尺寸。
- **组件联动**。在视频房送小花，评论区新增记录，屏幕中央播放透明礼物动效。

## 源码和测试

- [PageComponentKit](Sources/PageComponentKit) 包含公共协议、组件注册、布局更新和会话管理。
- [PageComponentKitMacros](Sources/PageComponentKitMacros) 实现两个 Swift 宏。
- [LiveRoom](Demo/Sources/LiveRoom) 包含房间布局、组件、Service 和 UIKit 宿主。

```sh
swift test
```
