# 作用域依赖注入

`StageKit` 提供面向会话与组件生命周期的协议驱动 DI，由 `@Component` 宏在编译期收集依赖清单。

## 注册 Service

定义业务协议、在 `Services` 扩展中声明 KeyPath，并在 `Stage.autoRegister(in:)` 注册工厂：

```swift
@MainActor
protocol RoomGifting: AnyObject {
    func send(_ gift: RoomGift)
}

extension Services {
    var roomGifting: ServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { resolver in
            RoomGiftService(messages: resolver.service(\.roomMessages))
        }.scope(.shared)
    }
}
```

工厂闭包支持传入 `ServiceResolver`，用于解析同运行时/会话中的其他 Service。

## 默认懒加载与可选 `@Injected`

`@Injected` **默认懒加载（Lazy）**——组件 `init()` 和 `bind(_:)` 时不创建实例，仅在首次读取该属性时触发创建并调用 `start(in:)`：

```swift
@Component
final class GiftButtonComponent {
    typealias State = RoomState

    // 强依赖：未注册时在 runtime.apply 前校验报错
    @Injected(\.roomGifting) private var gifts

    // 可选依赖：类型可空即可，未注册时安全返回 nil
    @Injected(\.analytics) private var analytics: (any Analytics)?
    @Injected private var logger: (any Logger)?

    lazy var view = UIButton()
}
```

## 4 档生命周期作用域

| Scope | 共享与停止时机 | 典型场景 |
| :--- | :--- | :--- |
| `.unique` | 每个注入属性在一次组件绑定期间独享实例，解绑即停止。 | 预览入口倒计时 |
| `.shared`（默认） | 当前会话内共享，最后一个声明该依赖的组件卸载后停止。 | 送礼事件流 |
| `.cached` | 当前会话内持续保留，直到切换会话或调用 `runtime.close()`。 | 房间聊天室服务 |
| `.runtime` | 跨会话持续存活，直到整个 `StageRuntime.close()`。 | 播放器池 / IM 长连接 |

## 与 Factory 共存

`Factory` 适合管理 App 级全局依赖（网络、登录态、数据库），`StageKit.Services` 专注管理会话/组件作用域服务：

- **推荐方式**：在 `autoRegister(in:)` 中桥接全局依赖，业务组件文件只需 `import StageKit`：
  ```swift
  func autoRegister(in services: Services) {
      services.roomGifting.register {
          RoomGiftService(api: Container.shared.apiClient())
      }.scope(.shared)
  }
  ```
- **同文件混用**：用 `@Factory.Injected` 与 `@StageKit.Injected` 区分即可（`@Component` 宏只匹配 `Injected` 和 `StageKit.Injected`，自动忽略其他模块属性）。
