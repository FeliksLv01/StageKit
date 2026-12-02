# Infinite-Feed Architecture

Coordinate vertical paging visibility, decoupled component messaging, and seamless player handoff.

## Visibility State Machine

In infinite-feed containers (such as vertical live-room or short-video pagers), cells transition through four visibility states represented by ``Visibility``:

1. ``Visibility/offScreen`` — Cell is outside the viewport or being recycled.
2. ``Visibility/onScreen`` — Cell entered the viewport while scrolling.
3. ``Visibility/willCenter`` — Drag ended targeting this cell; ideal for pre-warming media playback.
4. ``Visibility/centered`` — Paging settled on this cell; start active playback and timers.

Forward pager events via `runtime.setVisibility(_:)` or `canvas.setVisibility(_:)`. Components respond by implementing `visibilityDidChange(_:)`.

## Reactive Communication with `DataBoard`

``DataBoard`` provides a session-scoped, type-safe reactive key-value bus with optional value caching (automatically cleared on session switch or `runtime.close()`):

```swift
extension DataKey where Value == Bool {
    static let liveShouldMute = DataKey("live.shouldMute")
}

// Publisher
context.dataBoard.send(true, for: .liveShouldMute, cache: true)

// Subscriber (auto-cancels when DataSubscription deallocates)
context.dataBoard.subscribe(to: .liveShouldMute, replayCached: true) { muted in
    player.isMuted = muted
}.store(in: &subscriptions)
```

## Component-to-Component Protocol Lookups

Query active peer components directly without Objective-C runtime forwarding or leaking views to the view controller:

```swift
let audioSource = context.component(conformingTo: (any AudioSource).self)
for listener in context.components(conformingTo: (any BroadcastListener).self) {
    listener.didReceivePing("refresh")
}
```

## Resource Handoff (`HandoffPool`)

Use ``HandoffPool`` to transfer live resources (like an active media player) from a preview feed into a fullscreen room without black frames or leaks. If no consumer claims the resource before `ttl` elapses, `onExpire` stops and releases it automatically:

```swift
// Preview deposits active player (0.5s TTL)
pool.deposit(player, for: roomID, ttl: 0.5) { $0.stop() }

// Fullscreen claims player seamlessly
if let livePlayer = pool.take(for: roomID, as: LivePlayer.self) {
    attach(livePlayer)
}
```
