# Pluggable Layout Architecture

Decouple layout strategy from view controllers and components — choose flat Auto Layout, pure Frame, PinLayout, or Yoga.

## Overview

Instead of forcing a proprietary layout engine or nested `UIStackView`s, `StageKit` keeps ``StageCanvas`` completely flat (all active component views are direct subviews in z-order) and delegates geometry to a pluggable ``StageLayout``:

- **Flat Native Auto Layout (`prepare` + `update`)**: Use ``StageLayoutContext/guide(for:)`` to create virtual `UILayoutGuide` skeletons (zero extra `UIView`s, native hit-testing pass-through) and constrain component views directly. Multi-line `UILabel` resizing, `keyboardLayoutGuide`, RTL mirroring, cross-component relative constraints, and `UIView.animate` work natively with zero manual `setNeedsLayout()`.
- **Pure Frame / PinLayout / Yoga (`layoutSubviews`)**: Compute `CGRect` frames directly inside `layoutSubviews(in:)` with zero Auto Layout constraint overhead.
- **Hot-Swappable at Runtime**: Assign a new layout to `canvas.layout` (for example, portrait -> landscape or default -> server-driven JSON) — `StageCanvas` tears down the old layout, prepares the new one, and reuses every active component instance and `UIView`.

## Business-Data-Driven Layout

``StageLayoutContext`` exposes two channels for reacting to business data:

1. **`context.state`**: Updated automatically on every `runtime.apply(_:session:)`. Read `ctx.state` inside `update(in:)` or `layoutSubviews(in:)` to reposition components, resize widgets, or apply server-decoded JSON specs.
2. **`context.dataBoard`**: Subscribe inside `prepare(in:)` to react to high-frequency local signals (such as keyboard height or clean-screen toggles) without triggering a full `runtime.apply`.

## External Containers (e.g. React Native)

Call `canvas.registerExternalContainer(containerView, for: MyComponent.self)` to mount a component into an external placeholder container while preserving runtime reuse and lifecycle callbacks.
