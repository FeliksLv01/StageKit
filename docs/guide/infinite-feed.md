# Infinite-Feed Architecture

Coordinate vertical paging visibility, decoupled component messaging, and seamless player handoff across rooms.

## Visibility State Machine

In infinite-feed containers (vertical live-room or short-video pagers), cells transition through four `Visibility` states:

| State | Meaning | Typical Component Action |
| :--- | :--- | :--- |
| `.offScreen` | Cell is outside the viewport or recycled | Stop playback, pause timers |
| `.onScreen` | Cell entered viewport while scrolling | Prepare lightweight UI |
| `.willCenter` | Drag ended targeting this cell | Pre-warm media player |
| `.centered` | Paging settled on this cell | Start active playback & timers |

Forward pager events via `runtime.setVisibility(_:)` or `canvas.setVisibility(_:)`. Components respond by implementing `visibilityDidChange(_:)`.

## Combine Store (`Store` & `StoreKey`)

`Store` is a session-scoped, type-safe reactive key-value store powered by Combine (cached values are cleared automatically on session switch or `runtime.close()`):

```swift
extension StoreKey where Value == Bool {
    static let liveShouldMute = StoreKey("live.shouldMute")
}

// Cached state
context.store.set(true, for: .liveShouldMute)

// Transient event (not cached)
context.store.emit(true, for: .liveShouldMute)

// Subscribe with Combine AnyCancellable
context.store.publisher(for: .liveShouldMute, replayCached: true)
    .removeDuplicates()
    .sink { muted in player.isMuted = muted }
    .store(in: &cancellables)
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

Transfer live resources (such as an active player) from a preview feed into a fullscreen room without black frames or leaks. Unclaimed resources are automatically stopped when `ttl` elapses:

```swift
// Preview deposits active player (0.5s TTL)
pool.deposit(player, for: roomID, ttl: 0.5) { $0.stop() }

// Fullscreen claims player seamlessly
if let livePlayer = pool.take(for: roomID, as: LivePlayer.self) {
    attach(livePlayer)
}
```
