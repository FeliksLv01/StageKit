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

## State slices and transient events

The store creates a domain object on first access and shares it throughout the session. Switching sessions or calling `runtime.close()` releases the stored slices. Subscribe to the current instance in `bind(_:)` and cancel in `unbind()`. Typed event subscriptions survive session switches and receive only events sent while subscribed.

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
