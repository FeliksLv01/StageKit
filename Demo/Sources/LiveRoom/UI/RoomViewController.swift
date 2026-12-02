import StageKit
import UIKit

@MainActor
final class RoomViewController: UIViewController {
    enum Action {
        case page(Int), enter, leave, link, send(String), toggleChat
        case layout, widget, moveWidget, media(URL?)
    }

    let mode: RoomMode
    var onAction: ((Action) -> Void)?
    var onFirstAppearance: (() -> Void)?
    private let rooms: [Room]
    private let runtime: StageRuntime<LiveRoomDefinition>
    private var state: RoomState?
    private var ticker: Task<Void, Never>?
    private var isRoomVisible = false
    private var latestEvent = ""
    private weak var inspector: RoomInfoSheet?

    private lazy var canvas: RoomCanvas = {
        let canvas = RoomCanvas.roomHost()
        canvas.onMount(HeaderComponent.self) { [weak self] header in
            header.onAction = { [weak self] in self?.handleHeader($0) }
        }
        canvas.onMount(RoomEventWidgetComponent.self) { [weak self] widget in
            widget.onOpen = { [weak self] in self?.showRoomEvent() }
        }
        canvas.onMount(PreviewEntranceComponent.self) { [weak self] entrance in
            entrance.onEnter = { [weak self] in self?.onAction?(.enter) }
            entrance.canAdvance = { [weak self] in self?.canAdvance == true }
        }
        let attachToolbar: (RoomControlsView) -> Void = { [weak self] view in
            view.onAction = { [weak self, weak view] action in
                self?.handleControl(action, sendGift: view?.onSendGift)
            }
            view.setMenu(UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] complete in
                guard let self, let state else { return complete([]) }
                complete(makeMenu(for: state).children)
            }]))
        }
        canvas.onMount(PreviewToolbarComponent.self, perform: attachToolbar)
        canvas.onMount(VideoToolbarComponent.self, perform: attachToolbar)
        canvas.onMount(VoiceToolbarComponent.self, perform: attachToolbar)
        canvas.onMount(PartyToolbarComponent.self, perform: attachToolbar)
        return canvas
    }()
    private lazy var paging = {
        let view = RoomPager(page: canvas, rooms: rooms, mode: mode)
        view.onPage = { [weak self] offset in self?.onAction?(.page(offset)) }
        return view
    }()
    init(mode: RoomMode, rooms: [Room], runtime: StageRuntime<LiveRoomDefinition>) {
        self.mode = mode
        self.rooms = rooms
        self.runtime = runtime
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = RoomStyle.background
        RoomStyle.pin(paging, to: view)
        canvas.attach(to: runtime)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        canvas.viewWillAppear(animated)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isRoomVisible = true
        canvas.viewDidAppear(animated)
        onFirstAppearance?()
        onFirstAppearance = nil
        ownedPlayback?.play()
        startTicker()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isRoomVisible = false
        canvas.viewWillDisappear(animated)
        ownedPlayback?.pause()
        stopTicker()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        canvas.viewDidDisappear(animated)
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        paging.setContentInsets(view.safeAreaInsets)
    }

    private var toolbarComponentID: ComponentID? {
        runtime.componentIDs.first { $0.rawValue.hasSuffix("-toolbar") }
    }

    private var canAdvance: Bool {
        isRoomVisible && view.window?.windowScene?.activationState == .foregroundActive
            && presentedViewController == nil && !paging.isPaging
    }

    private var ownedPlayback: RoomPlaybackResource? {
        guard let playback = state?.playback, playback.backdrop.isDescendant(of: canvas) else { return nil }
        return playback
    }

    @discardableResult
    func render(_ state: RoomState, pageOffset: Int? = nil) -> Bool {
        loadViewIfNeeded()
        canvas.attach(to: runtime)
        let oldStage = runtime.view(for: RoomComponent.self)
        do {
            try runtime.enter(session: state.room.id) { store in
                store.session.roomState = state
                store.chat.messages = state.room.seedMessages + state.activity.messages
                store.link.isLinked = state.activity.linked
                store.session.mediaURL = state.activity.mediaURL
            }
        } catch {
            setEvent("布局加载失败 · \(error)")
            return false
        }

        let previous = self.state
        let roomChanged = previous?.room.id != state.room.id
        self.state = state
        if roomChanged { paging.showRoom(at: state.index) }
        if pageOffset != nil {
            let reused = oldStage === runtime.view(for: RoomComponent.self)
            setEvent(reused ? "切房复用舞台组件 · 已绑定新房间" : "切房创建舞台组件")
        }
        return true
    }

    func resetCountdown(enabled: Bool) {
        runtime.view(for: PreviewEntranceComponent.self)?.onReset?(enabled)
    }

    func setEvent(_ message: String) {
        latestEvent = message
        inspector?.updateDetail(diagnostics)
    }

    func holdStageSnapshot() -> UIView? {
        canvas.snapshot(of: runtime.view(for: RoomComponent.self))
    }

    private func startTicker() {
        stopTicker()
        ticker = Task { [weak self] in
            while !Task.isCancelled {
                do {
                    try await Task.sleep(nanoseconds: 1_000_000_000)
                } catch {
                    return
                }
                guard let self else { return }
                guard view.window?.windowScene?.activationState == .foregroundActive else { continue }
                inspector?.updateDetail(diagnostics)
            }
        }
    }

    private func stopTicker() {
        ticker?.cancel()
        ticker = nil
    }

    private var diagnostics: String {
        guard let playback = state?.playback, let stage = runtime.view(for: RoomComponent.self) else { return latestEvent }
        return """
        舞台组件  \(stage.accessibilityValue ?? "—")
        背景视图  \(playback.backdropID)
        播放资源  \(playback.id)
        底栏组件  \(toolbarComponentID?.rawValue ?? "—")
        布局模式  \(canvas.layoutMode.rawValue)
        \(playback.status)

        \(latestEvent)
        """
    }

    private func handleHeader(_ action: RoomHeaderView.Action) {
        guard let room = state?.room else { return }
        switch action {
        case .leave:
            onAction?(.leave)
        case .audience:
            showInfo(
                heading: "在线观众", detail: "当前 \(room.audience.formatted()) 人在线\n\n汽水电台\n小岛来信\n夏夜回声",
                id: "room.audience.detail"
            )
        case .ranking:
            showInfo(
                heading: "人气榜", detail: "\(room.title) · 第 \(room.rank) 名\n\n主播 \(room.host)\n本场人气 \(room.heat)",
                id: "room.ranking.detail"
            )
        }
    }

    private func showRoomEvent() {
        guard let event = state?.room.kind.widget else { return }
        showInfo(heading: event.title, detail: event.detail, id: "room.event-widget.detail")
    }

    var giftService: (any RoomGifting)? {
        runtime.service(\.roomGifting)
    }

    private func handleControl(_ action: RoomControlsView.Action, sendGift: (() -> Void)?) {
        switch action {
        case .compose:
            showTextInput(title: "发一条消息", placeholder: "说点什么…", actionTitle: "发送", id: "room.message.input") { [weak self] text in
                self?.onAction?(.send(String(text.prefix(100))))
            }
        case .link:
            runtime.store.emit(RoomMutePulseEvent())
            onAction?(.link)
        case .requestSong:
            showTextInput(title: "点一首歌", placeholder: "输入歌名", actionTitle: "点歌", id: "room.song.input") { [weak self] text in
                self?.onAction?(.send("点歌 · \(text.prefix(100))"))
            }
        case .gift:
            guard let sendGift else { return }
            let dialog = UIAlertController(title: "礼物", message: "给主播送一朵小花", preferredStyle: .actionSheet)
            dialog.addAction(UIAlertAction(title: "送小花", style: .default) { _ in sendGift() })
            dialog.addAction(UIAlertAction(title: "取消", style: .cancel))
            present(dialog, animated: true)
        }
    }

    private func makeMenu(for state: RoomState) -> UIMenu {
        var options: [UIMenuElement] = [
            menuAction("上一间", symbol: "chevron.up", id: "room.previous", action: .page(-1)),
            menuAction("下一间", symbol: "chevron.down", id: "room.next", action: .page(1)),
        ]
        if mode == .preview {
            options.append(UIAction(title: "重置 5 秒倒计时", image: UIImage(systemName: "timer")) { [weak self] _ in
                self?.resetCountdown(enabled: true)
            })
            options.append(UIAction(title: "取消自动进入", image: UIImage(systemName: "pause.circle")) { [weak self] _ in
                self?.resetCountdown(enabled: false)
            })
        } else {
            options.append(menuAction(
                state.activity.simulatesChat ? "停止模拟刷屏" : "模拟刷屏",
                symbol: "text.bubble", id: "room.chat-simulation", action: .toggleChat
            ))
            options.append(menuAction(
                state.activity.usesDynamicLayout ? "恢复默认布局" : "启用 DynamicLayout",
                symbol: "rectangle.on.rectangle", id: "room.layout", action: .layout
            ))
            if state.activity.usesDynamicLayout {
                options.append(menuAction(
                    state.activity.showsWidget ? "卸载浮层" : "加载浮层",
                    symbol: "square.stack", id: "room.widget", action: .widget
                ))
                if state.activity.showsWidget {
                    options.append(menuAction("移位并缩放", symbol: "arrow.up.left.and.arrow.down.right", id: "room.move-widget", action: .moveWidget))
                }
            }
        }
        let media = UIMenu(title: "测试视频", image: UIImage(systemName: "play.rectangle"), children: [
            menuAction("Big Buck Bunny", symbol: "play", id: "room.sample", action: .media(RoomMediaSamples.bigBuckBunny)),
            menuAction("Sintel", symbol: "play", id: "room.sample.sintel", action: .media(RoomMediaSamples.sintel)),
            menuAction("Tears of Steel", symbol: "play", id: "room.sample.tears", action: .media(RoomMediaSamples.tearsOfSteel)),
            UIAction(title: "输入视频地址", image: UIImage(systemName: "link")) { [weak self] _ in self?.editMediaURL() },
            menuAction("使用默认背景", symbol: "photo", id: "room.default-media", action: .media(nil)),
        ])
        let switchEngine = UIAction(
            title: canvas.layoutMode == .frame ? "切换为 SnapKit 布局" : "切换为 Frame 布局",
            image: UIImage(systemName: "square.grid.2x2")
        ) { [weak self] _ in
            guard let self else { return }
            canvas.layoutMode = canvas.layoutMode == .frame ? .snapKit : .frame
            setEvent("已热切换为 \(canvas.layoutMode.rawValue) 布局 · 组件实例全部复用")
        }
        let inspect = UIAction(title: "查看复用状态", image: UIImage(systemName: "waveform.path")) { [weak self] _ in
            guard let self else { return }
            inspector = showInfo(heading: "复用状态", detail: diagnostics, id: "room.diagnostics")
        }
        return UIMenu(children: [UIMenu(options: .displayInline, children: options), media, switchEngine, inspect])
    }

    private func menuAction(_ title: String, symbol: String, id: String, action: Action) -> UIAction {
        UIAction(title: title, image: UIImage(systemName: symbol), identifier: UIAction.Identifier(id)) { [weak self] _ in
            guard let self else { return }
            if case .page(let offset) = action {
                paging.move(by: offset)
            } else {
                onAction?(action)
            }
        }
    }

    private func editMediaURL() {
        showTextInput(
            title: "测试视频地址",
            message: "支持 HTTPS 的 MP4 或 HLS 播放地址",
            placeholder: "https://…",
            actionTitle: "播放",
            id: "room.media.input",
            keyboard: .URL,
            accepts: { Self.mediaURL(from: $0) != nil }
        ) { [weak self] text in
            guard let url = Self.mediaURL(from: text) else { return }
            self?.onAction?(.media(url))
        }
    }

    private static func mediaURL(from text: String) -> URL? {
        guard let url = URL(string: text), url.scheme?.lowercased() == "https", url.host?.isEmpty == false else { return nil }
        return url
    }

    private func showTextInput(
        title: String,
        message: String? = nil,
        placeholder: String,
        actionTitle: String,
        id: String,
        keyboard: UIKeyboardType = .default,
        accepts: @escaping (String) -> Bool = { !$0.isEmpty },
        action: @escaping (String) -> Void
    ) {
        let dialog = UIAlertController(title: title, message: message, preferredStyle: .alert)
        let submit = UIAlertAction(title: actionTitle, style: .default) { [weak dialog] _ in
            guard let text = dialog?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines),
                  accepts(text) else { return }
            action(text)
        }
        submit.isEnabled = false
        dialog.addTextField { [weak submit] field in
            field.placeholder = placeholder
            field.keyboardType = keyboard
            field.accessibilityIdentifier = id
            field.addAction(UIAction { [weak field, weak submit] _ in
                let text = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                submit?.isEnabled = accepts(text)
            }, for: .editingChanged)
        }
        dialog.addAction(UIAlertAction(title: "取消", style: .cancel))
        dialog.addAction(submit)
        present(dialog, animated: true)
    }

    @discardableResult
    private func showInfo(heading: String, detail: String, id: String) -> RoomInfoSheet {
        let sheet = RoomInfoSheet(heading: heading, detail: detail, detailID: id)
        present(sheet, animated: true)
        return sheet
    }
}
