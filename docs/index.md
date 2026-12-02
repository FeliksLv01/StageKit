---
layout: home

hero:
  name: StageKit
  text: UIKit Componentization & Infinite-Feed Container
  tagline: Macro-powered, zero-lock-in Swift framework for live rooms, short-video feeds, voice rooms, and high-frequency interactive iOS screens.
  actions:
    - theme: brand
      text: Get Started
      link: /guide/getting-started
    - theme: alt
      text: Pluggable Layout
      link: /guide/layout
    - theme: alt
      text: GitHub
      link: https://github.com/FeliksLv01/StageKit

features:
  - title: Pluggable StageLayout
    details: Flat StageCanvas hosting with zero UIStackView overhead. Plug in pure CGRect Frame, SnapKit, native UILayoutGuide Auto Layout, PinLayout, or Yoga — and hot-swap layouts at runtime without recreating views.
  - title: Lazy, Macro-Validated Scoped DI
    details: "@Injected is lazy by default. Non-optional properties are validated at runtime apply; optional types resolve safely to nil. Supports service-to-service DI, 4 lifecycle scopes, and clean coexistence with Factory."
  - title: Combine Store & Zero Global State Coupling
    details: Session-scoped StageState slices with @Published properties and typed Combine events with zero monolithic State generic — components subscribe only to what they need and reuse cleanly across pages.
  - title: Infinite-Feed Ready
    details: Built-in Visibility state machine (offScreen, onScreen, willCenter, centered) and TTL-guarded HandoffPool for seamless preview-to-fullscreen player transitions.
---

## LiveRoomDemo Preview

<div style="display: flex; flex-wrap: wrap; gap: 20px; justify-content: center; margin-top: 24px;">
  <figure style="margin: 0; text-align: center;">
    <img src="/images/demo-preview.png" alt="Live Preview" style="width: 240px; border-radius: 16px; box-shadow: 0 8px 24px rgba(0,0,0,0.2);" />
    <figcaption style="margin-top: 8px; font-size: 13px; opacity: 0.75;">Live Preview</figcaption>
  </figure>
  <figure style="margin: 0; text-align: center;">
    <img src="/images/demo-flow.gif" alt="Preview to Fullscreen Handoff" style="width: 240px; border-radius: 16px; box-shadow: 0 8px 24px rgba(0,0,0,0.2);" />
    <figcaption style="margin-top: 8px; font-size: 13px; opacity: 0.75;">Preview → Fullscreen Handoff</figcaption>
  </figure>
  <figure style="margin: 0; text-align: center;">
    <img src="/images/demo-fullscreen.png" alt="Fullscreen Live Room" style="width: 240px; border-radius: 16px; box-shadow: 0 8px 24px rgba(0,0,0,0.2);" />
    <figcaption style="margin-top: 8px; font-size: 13px; opacity: 0.75;">Fullscreen Live Room</figcaption>
  </figure>
</div>
