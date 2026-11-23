import Combine
import UIKit

@MainActor
final class LiveRoomExperience {
    private let store = RoomStore()
    private let chatSimulation = RoomChatSimulation()
    private lazy var playback = RoomPlaybackResource()
    private var index = 0
    private var fullRoom: RoomViewController?
    private var observedGiftService: RoomGiftService?
    private var giftSubscription: AnyCancellable?
    private var isTransitioning = false
    private var memoryWarningSubscription: AnyCancellable?

    private lazy var preview = {
        let controller = RoomViewController(mode: .preview, rooms: store.rooms)
        controller.tabBarItem = UITabBarItem(title: "直播", image: UIImage(systemName: "dot.radiowaves.left.and.right"), tag: 1)
        controller.onAction = { [weak self] in self?.handle($0, mode: .preview) }
        controller.onFirstAppearance = { [weak self] in self?.showInitialPreview() }
        return controller
    }()

    private(set) lazy var tabBar = {
        let controller = UITabBarController()
        let home = HomeViewController { [weak controller] in controller?.selectedIndex = 1 }
        controller.setViewControllers([home, preview], animated: false)
        controller.tabBar.tintColor = RoomStyle.accent
        return controller
    }()

    init() {
        memoryWarningSubscription = NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)
            .sink { [weak self] _ in self?.playback.clearCachedItems() }
    }

    private var room: Room { store.rooms[index] }

    private func showInitialPreview() {
        render(preview)
        preview.setEvent("从直播 Tab 进入预览")
        preview.resetCountdown(enabled: true)
    }

    private func handle(_ action: RoomViewController.Action, mode: RoomMode) {
        guard !isTransitioning else { return }
        let activeMode: RoomMode = fullRoom == nil ? .preview : .full
        guard activeMode == mode else { return }

        switch action {
        case .page(let offset):
            changePage(by: offset)
        case .enter:
            enterRoom()
        case .leave:
            leaveRoom()
        case .media:
            updateActivity(for: action, in: fullRoom ?? preview)
        case .link, .send, .toggleChat, .layout, .widget, .moveWidget:
            guard let fullRoom else { return }
            updateActivity(for: action, in: fullRoom)
        }
    }

    private func changePage(by offset: Int) {
        let count = store.rooms.count
        let previousIndex = index
        index = (index + offset + count) % count
        let controller = fullRoom ?? preview
        guard render(controller, offset: offset) else {
            index = previousIndex
            return
        }

        if fullRoom == nil {
            preview.resetCountdown(enabled: true)
        } else {
            updateChatSimulation()
        }
    }

    private func enterRoom() {
        guard tabBar.selectedViewController === preview, tabBar.presentedViewController == nil else { return }
        let snapshot = preview.holdStageSnapshot()
        let controller = RoomViewController(mode: .full, rooms: store.rooms)
        controller.onAction = { [weak self] in self?.handle($0, mode: .full) }
        controller.modalPresentationStyle = .fullScreen
        controller.modalTransitionStyle = .crossDissolve
        guard render(controller) else {
            snapshot?.removeFromSuperview()
            return
        }

        preview.resetCountdown(enabled: false)
        isTransitioning = true
        fullRoom = controller
        controller.setEvent("接续预览的背景和播放资源")
        tabBar.present(controller, animated: !UIAccessibility.isReduceMotionEnabled) { [weak self] in
            snapshot?.removeFromSuperview()
            self?.isTransitioning = false
            self?.updateChatSimulation()
        }
    }

    private func leaveRoom() {
        guard let fullRoom else { return }
        let snapshot = fullRoom.holdStageSnapshot()
        preview.resetCountdown(enabled: false)
        guard render(preview) else {
            snapshot?.removeFromSuperview()
            return
        }

        isTransitioning = true
        chatSimulation.stop()
        observeGifts(from: nil)
        preview.setEvent("已同步房间及最新消息 · 接续播放资源")
        fullRoom.dismiss(animated: !UIAccessibility.isReduceMotionEnabled) { [weak self] in
            snapshot?.removeFromSuperview()
            fullRoom.releaseRoom()
            self?.fullRoom = nil
            self?.isTransitioning = false
        }
    }

    @discardableResult
    private func render(_ controller: RoomViewController, offset: Int? = nil) -> Bool {
        let activity = store.activity(for: room)
        let layout: RoomLayoutInfo
        switch controller.mode {
        case .preview:
            layout = PreviewLayout().layout(for: activity)
        case .full:
            let native = FullRoomLayout(kind: room.kind).layout(for: activity)
            do {
                if activity.usesDynamicLayout {
                    let payload = try DynamicLayout.export(native)
                    let reply = try DynamicLayout.simulateUpdate(to: payload, activity: activity)
                    layout = try DynamicLayout.receive(reply)
                } else {
                    layout = native
                }
            } catch {
                controller.setEvent("动态布局读取失败 · \(error)")
                return false
            }
        }
        let state = RoomState(room: room, mode: controller.mode, activity: activity, layout: layout, playback: playback)
        let rendered = controller.render(state, index: index, total: store.rooms.count, pageOffset: offset)
        if rendered && controller.mode == .full { observeGifts(from: controller) }
        return rendered
    }

    private func updateActivity(for action: RoomViewController.Action, in controller: RoomViewController) {
        let previous = store.activity(for: room)
        store.update(room) { activity in
            switch action {
            case .link:
                activity.linked.toggle()
            case .send(let text):
                activity.append(RoomMessage(sender: "我", text: text))
            case .toggleChat:
                activity.simulatesChat.toggle()
            case .media(let url):
                activity.mediaURL = url
            case .layout:
                activity.usesDynamicLayout.toggle()
            case .widget:
                activity.showsWidget.toggle()
            case .moveWidget:
                activity.widgetAtBottom.toggle()
            default:
                break
            }
        }

        guard render(controller) else {
            store.update(room) { $0 = previous }
            return
        }

        switch action {
        case .toggleChat: updateChatSimulation()
        default: break
        }

        let activity = store.activity(for: room)
        let event = switch action {
        case .link: activity.linked ? "已连麦 · 重新计算当前布局" : "连麦已结束 · 重新计算当前布局"
        case .send: "消息已写入房间状态 · 返回 Tab 可见"
        case .toggleChat: activity.simulatesChat ? "已开启模拟刷屏" : "已停止模拟刷屏"
        case .media(let url): url == nil ? "已切回默认背景" : "已更新测试视频地址"
        case .layout: activity.usesDynamicLayout ? "已应用动态布局 JSON" : "已应用默认布局"
        case .widget: activity.showsWidget ? "动态布局 JSON 加入浮层组件" : "动态布局 JSON 移除浮层组件"
        case .moveWidget: "动态布局 JSON 更新位置和尺寸 · 浮层实例复用"
        default: ""
        }
        controller.setEvent(event)
    }

    private func observeGifts(from controller: RoomViewController?) {
        let service = controller?.giftService
        guard observedGiftService !== service else { return }

        giftSubscription?.cancel()
        observedGiftService = service
        giftSubscription = service?.sentGifts.sink { [weak self, weak controller] event in
            guard let self, let controller, fullRoom === controller, !isTransitioning,
                  event.session == room.id else { return }
            recordGift(event, in: controller)
        }
    }

    private func recordGift(_ event: RoomGiftEvent, in controller: RoomViewController) {
        let previous = store.activity(for: room)
        store.update(room) { $0.append(RoomMessage(sender: "我", text: event.gift.announcement)) }
        if render(controller) {
            controller.setEvent("收到送礼事件 · 已写入房间评论")
        } else {
            store.update(room) { $0 = previous }
        }
    }

    private func updateChatSimulation() {
        chatSimulation.stop()
        guard fullRoom != nil, store.activity(for: room).simulatesChat else { return }
        let session = room.id
        chatSimulation.start(in: room) { [weak self] messages in
            guard let self, !isTransitioning, room.id == session, let fullRoom,
                  UIApplication.shared.applicationState == .active else { return }
            store.update(room) { $0.append(contentsOf: messages) }
            render(fullRoom)
        }
    }
}
