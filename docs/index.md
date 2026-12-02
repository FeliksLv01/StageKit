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
  - title: Type-Safe DataBoard & Protocol Lookups
    details: Session-scoped reactive KV bus with optional caching plus zero-runtime-hack component(conformingTo:) lookups — eliminate view-callback glue in view controllers.
  - title: Infinite-Feed Ready
    details: Built-in Visibility state machine (offScreen, onScreen, willCenter, centered) and TTL-guarded HandoffPool for seamless preview-to-fullscreen player transitions.
---
