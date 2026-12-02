# 核心 API 参考

| 符号 | 职责 |
| :--- | :--- |
| `@Component(_:services:)` | 附着宏，自动生成 `Component` 遵循、`ComponentID` 与 `@Injected` 依赖元数据。 |
| `Component` | 组件协议，定义 `view`、`isActive(in:)`、`bind(_:)`、`unbind()`、挂载/可见性/布局生命周期。 |
| `Stage` | 定义协议，负责 `registerComponents(in:)`、`autoRegister(in:)` 及可选 `components(in:)`。 |
| `StageRuntime` | 协调组件装配与复用（`enter` / `reload` / `close`）、Session 切换、作用域服务、`store` 与 `visibility`。 |
| `StageCanvas` | 扁平 `UIView` 画布，直接挂载活跃组件视图并将排版委托给 `StageLayout`。 |
| `StageViewController` | 内置 `StageCanvas` 的 `UIViewController`，自动转发出现/消失生命周期。 |
| `StageLayout` | 非泛型可插拔布局协议（`prepare`、`update`、`layoutSubviews`、`teardown`）。 |
| `StageLayoutContext` | 提供 `canvas`、`componentIDs`、`store`、`safeAreaInsets`、`view(for:)` 与命名 `guide(for:)`。 |
| `Context` | 传入 `Component.bind(_:)`，包含 `session`、`store`、`service(_:)` 及组件协议查找。 |
| `@Injected` | 默认懒加载属性包装器，非空类型强校验，可空类型安全返回 `nil`。 |
| `Service` / `Services` / `ServiceScope` | 4 档作用域服务注册（`.unique` / `.shared` / `.cached` / `.runtime`）与启停生命周期。 |
| `Store` / `StoreKey` | 会话级 Combine 响应式 KV 存储（`set` / `emit` / 下标 / `publisher(for:)` / `subscribe(to:)`）。 |
| `HandoffPool` | 带 TTL 自动回收的资源交接池。 |
| `Visibility` | 无限流可见性状态（`.offScreen` / `.onScreen` / `.willCenter` / `.centered`）。 |
