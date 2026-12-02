# ``StageKit``

A macro-powered, high-performance UIKit componentization and infinite-feed container framework.

## Overview

`StageKit` is designed for complex, high-frequency interactive iOS screens such as live-streaming rooms, short-video feeds, voice rooms, and media players. It separates component orchestration from layout algorithms:

- **Pluggable `StageLayout` Architecture**: ``StageCanvas`` mounts all active component views directly as flat subviews and delegates positioning to a pluggable ``StageLayout`` — use flat native `UILayoutGuide` + Auto Layout (or SnapKit), pure `CGRect` Frame calculation, PinLayout, or Yoga without coupling components or view controllers.
- **Self-Declared Activation & Business-Data-Driven Layout**: Components declare `isActive(for:)` (inactive components are never instantiated), while ``StageLayout`` reads `context.state` and subscribes to high-frequency `context.dataBoard` signals (e.g. keyboard height, clean-screen mode, server JSON specs).
- **Lazy, Macro-Validated Scoped DI**: Declare dependencies with ``Injected`` (lazy by default; non-optional for required, optional types for weak dependencies), resolve peer services in factory closures, and choose from 4 lifecycle scopes (`.unique`, `.shared`, `.cached`, `.runtime`).
- **Infinite-Feed Communication & Handoff**: Type-safe reactive ``DataBoard``, zero-runtime-hack protocol lookups on ``Context``, fine-grained ``Visibility`` states, and TTL-guarded ``HandoffPool`` for seamless preview-to-fullscreen transitions.

## Topics

### Essentials

- <doc:GettingStarted>
- ``Stage``
- ``StageRuntime``
- ``Component``
- ``Component(_:services:)``
- ``ComponentRegistry``
- ``ComponentListBuilder``
- ``Context``

### Pluggable Layout & UIKit Hosting

- <doc:PluggableLayout>
- ``StageLayout``
- ``StageLayoutContext``
- ``AnchorID``
- ``StageCanvas``
- ``StageViewController``
- ``StageError``

### Dependency Injection

- <doc:DependencyInjection>
- ``Injected``
- ``Service``
- ``Services``
- ``ServiceEntry``
- ``ServiceScope``
- ``ServiceResolver``

### Infinite-Feed Communication & Handoff

- <doc:InfiniteFeedArchitecture>
- ``DataBoard``
- ``DataKey``
- ``DataSubscription``
- ``Visibility``
- ``HandoffPool``
