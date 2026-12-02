# 无限流架构

为上下滑直播间、短视频流等无限流容器提供可见性状态机、解耦通信与播放器无缝交接。

## 可见性状态机（`Visibility`）

| 状态 | 语义 | 典型组件行为 |
| :--- | :--- | :--- |
| `.offScreen` | 离开屏幕或 Cell 回收 | 停止播放、暂停定时器 |
| `.onScreen` | 滑动进入视口 | 准备轻量 UI |
| `.willCenter` | 松手确定目标页 | 提前预热播放器 |
| `.centered` | 分页停稳成为当前页 | 正式起播与启动计时 |

通过 `runtime.setVisibility(_:)` 或 `canvas.setVisibility(_:)` 透传分页事件，组件实现 `visibilityDidChange(_:)` 响应。

## 状态切片与瞬态事件

`Store` 在首次读取时创建领域状态。同一会话共享同一实例。切换会话或调用 `runtime.close()` 时会移除状态切片。组件在 `bind(_:)` 中订阅当前实例，在 `unbind()` 中取消订阅。按类型订阅的事件可跨会话接收，只投递给发送时的订阅者。

```swift
@MainActor
final class PlaybackState: StageState {
    @Published var isMuted = false
}

struct MutePulse {}

@Component
final class MuteIndicatorComponent {
    @StoreState private var playback: PlaybackState
    lazy var view = UILabel()
    private var cancellables: Set<AnyCancellable> = []

    func bind(_ context: Context) {
        playback.$isMuted.removeDuplicates().sink { [weak self] muted in
            self?.view.isHidden = !muted
        }.store(in: &cancellables)
        context.store.subscribe(to: MutePulse.self) { [weak self] _ in
            self?.playback.isMuted = true
        }.store(in: &cancellables)
    }

    func unbind() { cancellables.removeAll() }
}

runtime.store.emit(MutePulse())
```

## 组件间协议查找

无需 Objective-C runtime 消息转发，直接从 `Context` 按协议查找活跃组件：

```swift
let audioSource = context.component(conformingTo: (any AudioSource).self)
for listener in context.components(conformingTo: (any BroadcastListener).self) {
    listener.didReceivePing("refresh")
}
```

## 资源交接池（`HandoffPool`）

用于预览流 → 正式全屏房无缝移交活着的播放器或 RTC 会话。若超时（`ttl`）无人取走，自动回调 `onExpire` 释放，杜绝泄漏：

```swift
// 预览页放入播放器（0.5s TTL）
pool.deposit(player, for: roomID, ttl: 0.5) { $0.stop() }

// 正式房无缝接手
if let livePlayer = pool.take(for: roomID, as: LivePlayer.self) {
    attach(livePlayer)
}
```
