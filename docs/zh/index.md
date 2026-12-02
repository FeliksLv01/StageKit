---
layout: home

hero:
  name: StageKit
  text: UIKit 组件化与无限流容器框架
  tagline: 基于 Swift 宏的高性能容器框架，专为直播间、短视频流、语音房等高频交互场景设计。
  actions:
    - theme: brand
      text: 快速开始
      link: /zh/guide/getting-started
    - theme: alt
      text: 可插拔布局
      link: /zh/guide/layout
    - theme: alt
      text: GitHub
      link: https://github.com/FeliksLv01/StageKit

features:
  - title: 可插拔 StageLayout
    details: StageCanvas 扁平挂载所有组件视图，零 UIStackView、零隐式包装层。自由接入纯 Frame、SnapKit、原生 UILayoutGuide、PinLayout 或 Yoga，支持运行期热切换且 100% 复用视图。
  - title: 默认懒加载的宏校验 DI
    details: "@Injected 默认懒加载；非空属性在 apply 前强校验，可空类型安全返回 nil。支持 Service 间工厂依赖注入、4 档生命周期作用域，并与 Factory 零冲突共存。"
  - title: 强类型 DataBoard 与协议通信
    details: 会话级响应式 KV 总线（支持缓存读回）+ 零 runtime 魔法的 component(conformingTo:) 协议查找，彻底消灭 VC 里的视图回调胶水。
  - title: 原生适配无限流场景
    details: 内置 Visibility 可见性状态机（offScreen / onScreen / willCenter / centered）与带 TTL 自动回收的 HandoffPool，无缝承接预览进房与上下滑切房。
---
