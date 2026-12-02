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

## 响应式总线（`DataBoard`）

`DataBoard` 是会话级强类型响应式 KV 总线，支持可选缓存（切换 Session 或 `runtime.close()` 时自动清空）：

```swift
extension DataKey where Value == Bool {
    static let liveShouldMute = DataKey("live.shouldMute")
}

// 发送方
context.dataBoard.send(true, for: .liveShouldMute, cache: true)

// 订阅方（DataSubscription 销毁时自动取消订阅）
context.dataBoard.subscribe(to: .liveShouldMute, replayCached: true) { muted in
    player.isMuted = muted
}.store(in: &subscriptions)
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
