# PageComponentKit

一套基于 Swift 和宏的页面组件化方案。页面由独立的组件构成，布局决定本次显示哪些组件、放在哪个区域，Service 提供组件需要共享的能力。运行时负责装配组件、复用视图和管理会话生命周期。

以直播间为例，预览页和全屏页都用得到主播信息、舞台和评论，但正式房间才需要互动底栏。一个全屏页面里，视频房连麦时才出现麦位，语音房一直显示麦位，派对房又可以把麦位放到舞台上方。房型或业务状态变化时，页面重新提交一份布局。仍在布局里的组件继续使用原有实例。

## 页面怎么组成

| 职责 | 对应类型 |
| --- | --- |
| 提供视图、绑定业务上下文、处理状态更新 | `PageComponent` |
| 声明可用组件、Service 及每种页面状态的布局 | `PageDefinition` |
| 声明区域与组件归属 | `PagePlacement`、`PageLayoutBuilder` |
| 将组件视图挂载到原生或动态（如 RN）槽位容器 | `PageLayoutHost`、`PageSlot` |
| 提供播放、计时、事件流等会话能力 | `PageService` |
| 对比新旧布局，装配组件和 Service | `PageRuntime` |

`@PageComponent` 生成协议遵循、组件 ID 和 Service 依赖声明。页面注册组件有两种方式：组件较少时可以直接用 `@PageManifest(...)` 生成注册表；组件较多或需要按业务模块分组时，直接遵循 `PageDefinition` 实现 `registerComponents(in:)`（集中注册或按模块扩展皆可），编译器同样检查状态类型和视图类型是否匹配。布局可以由本地代码生成，也可以由业务层把 JSON 转成 `PagePlacement`。

组件可以直接标注 `@PageComponent`。宏会去掉类名末尾的 `Component`，将驼峰名称转成小写连字符 ID，例如 `PreviewEntranceComponent.id.rawValue` 为 `"preview-entrance"`。静态布局直接写 `.init(PreviewEntranceComponent.self, in: .centerEntrance)`，运行时负责组件的匹配和复用。如果动态布局已经约定了其他 ID，或需要在类改名后继续兼容旧 JSON，可以显式指定，例如 `@PageComponent("toolbar.video")`。

UIKit 宿主 `PageLayoutHost` 采用插槽模式（`PageSlot`）并与页面生命周期自动联动：
- **原生页面**：在 `viewDidLoad` 里用 `lazy var` 搭好所需容器并调用一次 `host.attach(to: runtime)`，槽位支持直接 `.pin(to:)`、原生 Auto Layout / frame `.mount(in:)`、纵/横 `.stack(_:)` 或 `.custom(...)`，不再需要每次手调 `render`。
- **RN 动态布局**：支持 `register(_:for:)` / `unregister(_:)` 动态注册和注销占位容器，槽位就绪时自动懒加载并挂载组件视图。
- **组件生命周期**：除 `bind` / `update` / `unbind` 外，组件按需覆写 `willMount` / `didMount` / `willUnmount` / `didUnmount` / `willAppear` / `didAppear` / `willDisappear` / `didDisappear` / `didLayout`。

完整示例见 [房间区域](Demo/Sources/LiveRoom/Layout/RoomLayoutInfo.swift)、[房间布局](Demo/Sources/LiveRoom/Layout/LiveRoomDefinition.swift) 和 [房间画布](Demo/Sources/LiveRoom/UI/RoomCanvas.swift)。

## 快速开始

将仓库添加为 Swift Package，选择库产品 `PageComponentKit`。本地开发可以直接添加仓库根目录。需要 Swift 6.4，库支持 iOS 17+ 和 macOS 14+，UIKit 示例运行在 iOS。

示例沿用 Demo 的 target 设置，将 Xcode 的 `SWIFT_DEFAULT_ACTOR_ISOLATION` 设为 `MainActor`。如果业务 target 用 SwiftPM 管理，可以在 target 的 `swiftSettings` 里添加 `.defaultIsolation(MainActor.self)`。

下面的页面始终显示标题，连麦时在同一个区域插入麦位。宿主用 `try PageRuntime(RoomPage())` 创建运行时，状态变化时调用 `renderRoom`。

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

    private lazy var label = {
        let label = UILabel()
        label.text = "连麦中"
        return label
    }()

    func makeView() -> UILabel { label }
}

enum RoomRegion: Hashable { case header, content }

@PageManifest(RoomTitleComponent.self, MicPanelComponent.self)
struct RoomPage {
    typealias State = RoomState
    typealias Region = RoomRegion
    typealias Content = UIView

    @PageLayoutBuilder<RoomRegion>
    static func layout(for state: RoomState) -> [PagePlacement<RoomRegion>] {
        RoomTitleComponent.place(in: .header)
        if state.isLinked {
            MicPanelComponent.place(in: .content)
        }
    }
}

func makeHost(stack: UIStackView) -> PageLayoutHost<RoomPage> {
    let host = PageLayoutHost<RoomPage> { region in
        switch region {
        case .header: .stack(stack, order: 0, alignment: .leading)
        case .content: .stack(stack, order: 1)
        }
    }
    host.onMount(RoomTitleComponent.self) { label in
        label.accessibilityTraits.insert(.header)
    }
    return host
}

func bindHost(_ host: PageLayoutHost<RoomPage>, to runtime: PageRuntime<RoomPage>) {
    // 在 viewDidLoad 中绑定一次，后续 runtime.apply 自动触发挂载与卸载
    host.attach(to: runtime)
}

func renderRoom(_ state: RoomState, session: PageSessionID,
                runtime: PageRuntime<RoomPage>) throws {
    try runtime.apply(state, session: session)
}
```

`@PageLayoutBuilder` 支持 `if`、`switch`、`for` 和已有的 placement 数组。同一区域内的组件按声明顺序排列。页面也可以直接返回 `[PagePlacement<Region>]`。

组件的 `makeView()` 可以返回具体的 UIKit 类型。上例中 `onMount` 的参数会推导为 `UILabel`。视图首次挂入宿主或从其他宿主返回时触发回调，同一宿主内的状态更新、排序和尺寸变化沿用原回调。

默认隔离由 target 提供，宏负责生成协议遵循。使用默认非隔离的 target 时，可在组件和页面定义上显式标注 `@MainActor`。

## 组件和 Service 何时复用

- **同一个会话内更新布局**。同 ID 的组件及其视图继续使用，运行时调用 `update`。新出现的组件执行 `bind`，移除的组件执行 `unbind`。
- **切换会话**。例如全屏页从 A 房滑到 B 房，同 ID 的组件和视图仍可保留。运行时先解绑旧会话，再用新状态和新 Service 重新执行 `bind`。
- **关闭页面**。宿主调用 `runtime.close()` 解绑组件并停止当前 Service。需要继续展示空宿主时，用 `host.render(runtime)` 卸载之前的视图和约束。

## 按业务协议注入 Service

业务方定义协议，在实现文件中扩展 `PageServices` 提供注册方法，由页面定义的实例方法 `autoRegister(in:)` 统一调用。运行时初始化时装配工厂，首次读取依赖时才创建实例。需要响应会话开始和结束的实现类遵循 `PageService`。

```swift
@MainActor
protocol RoomGifting: AnyObject {
    var sentGifts: AnyPublisher<RoomGiftEvent, Never> { get }
    func send(_ gift: RoomGift)
}

extension PageServices {
    var roomGifting: PageServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { RoomGiftService() }.scope(.shared)
    }
}

extension LiveRoomDefinition {
    func autoRegister(in services: PageServices) {
        services.registerRoomGiftService()
        // 在这里调用其他能力的注册方法
    }
}
```

在组件里写 `@PageInjected(\.roomGifting) private var gifts`，Swift 从注册属性推导协议类型。组件可以在绑定后用 `gifts.send(.flower)` 送礼，也可以订阅 `gifts.sentGifts`。宏从注入声明收集依赖，页面在应用布局前校验注册是否齐全。宿主通过 `runtime.service(\.roomGifting)` 查询当前会话可用的共享实例。完整示例见 [RoomGiftService](Demo/Sources/LiveRoom/Services/RoomGiftService.swift) 和 [GiftEffectComponent](Demo/Sources/LiveRoom/Components/RoomOverlayComponents.swift)。

同一协议可以有多个命名注册项，组件用 KeyPath 选定其中一个，每项独立管理 scope。协议只有一个注册项时，也可以用 `@PageInjected private var gifts: any RoomGifting` 或 `runtime.service((any RoomGifting).self)`；有多个匹配项时，按类型查询返回 `nil`，只按类型声明必需依赖的组件会在装配时报告歧义。

| Scope | 共享与停止时机 | 直播间示例 |
| --- | --- | --- |
| `.unique` | 每个注入属性在一次组件绑定期间持有自己的实例，解绑后停止。页面级查询返回 `nil` | 预览入口的倒计时 |
| `.shared`（默认） | 当前会话内共享，最后一个声明该依赖的组件卸载后停止。同一次布局更新中有新组件接手时沿用原实例 | 工具栏和动效组件的送礼事件 |
| `.cached` | 当前会话内共享，即使布局中已无组件使用，也保留到切换会话或关闭页面 | 播放服务和模拟 IM 服务 |

每个 runtime 独立管理会话。Demo 的预览和全屏控制器由同一个直播间宿主传入 runtime，因此同房转场可以复用服务和视图。切房时会先解绑旧组件，再为新会话绑定依赖。宿主即使还持有旧服务的引用，runtime 也会按时调用其 `stop()`。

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
