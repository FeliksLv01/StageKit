import AVFoundation
import StageKit
import UIKit

@MainActor
final class RoomPlaybackResource {
    let id = DemoID.make()
    let backdropID = DemoID.make()

    private let playerID = DemoID.make()
    private let player = AVPlayer()
    private let cache = RoomPlaybackCache()
    private var key: RoomPlaybackCache.Key?
    private var itemID: String?
    private var pendingSeek: CMTime?
    private var selection = 0
    private var cacheHit = false
    private var wantsPlayback = false
    private var displayObserver: NSKeyValueObservation?
    private var itemObserver: NSKeyValueObservation?
    private var endObserver: NSObjectProtocol?

    private(set) lazy var backdrop = {
        let view = RoomBackdropView(kind: .video)
        view.videoLayer.player = player
        displayObserver = view.videoLayer.observe(\.isReadyForDisplay, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in self?.refreshVideoVisibility() }
        }
        return view
    }()

    init() {
        player.isMuted = true
    }

    isolated deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        player.pause()
    }

    func setSource(_ url: URL?, for room: Room) {
        backdrop.update(kind: room.kind)
        let nextKey = url.map { RoomPlaybackCache.Key(room: room.id, url: $0) }
        guard key != nextKey else { return }

        player.pause()
        let cached = nextKey.flatMap { cache.take($0) }
        cacheCurrentItem()
        stopObservingItem()
        player.currentItem?.cancelPendingSeeks()
        selection += 1
        key = nextKey
        pendingSeek = cached?.resumeTime
        cacheHit = cached != nil
        backdrop.videoLayer.opacity = 0

        guard let nextKey else {
            itemID = nil
            player.replaceCurrentItem(with: nil)
            return
        }

        let item = cached?.item ?? AVPlayerItem(url: nextKey.url)
        item.preferredForwardBufferDuration = 8
        itemID = cached?.id ?? DemoID.make()
        observe(item, selection: selection)
        player.replaceCurrentItem(with: item)

        if let pendingSeek {
            let currentSelection = selection
            let tolerance = CMTime(seconds: 0.1, preferredTimescale: 600)
            player.seek(to: pendingSeek, toleranceBefore: tolerance, toleranceAfter: tolerance) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, selection == currentSelection else { return }
                    self.pendingSeek = nil
                    refreshVideoVisibility()
                    if wantsPlayback { player.play() }
                }
            }
        } else {
            refreshVideoVisibility()
            if wantsPlayback { player.play() }
        }
    }

    func mute() {
        player.isMuted = true
    }

    func play() {
        wantsPlayback = true
        if pendingSeek == nil { player.play() }
    }

    func pause() {
        wantsPlayback = false
        player.pause()
    }

    func clearCachedItems() {
        cache.removeAll()
    }

    private func cacheCurrentItem() {
        guard let key, let itemID, let item = player.currentItem, item.status != .failed else { return }
        let time = pendingSeek ?? player.currentTime()
        let resumeTime = item.duration.isNumeric && time.isNumeric && time > .zero && time < item.duration ? time : nil
        cache.store(.init(key: key, item: item, id: itemID, resumeTime: resumeTime))
    }

    private func observe(_ item: AVPlayerItem, selection: Int) {
        itemObserver = item.observe(\.status, options: [.new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self, self.selection == selection else { return }
                refreshVideoVisibility()
            }
        }
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.selection == selection, wantsPlayback,
                      player.currentItem?.duration.isNumeric == true else { return }
                player.seek(to: .zero)
                player.play()
            }
        }
    }

    private func stopObservingItem() {
        itemObserver = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
    }

    private func refreshVideoVisibility() {
        let layer = backdrop.videoLayer
        layer.opacity = pendingSeek == nil && layer.isReadyForDisplay && player.currentItem?.status == .readyToPlay ? 1 : 0
    }

    var status: String {
        let playerStatus = "播放器  \(playerID)"
        guard let item = player.currentItem, let itemID else { return playerStatus + "\n默认背景" }
        let heading = playerStatus + "\n媒体项  \(itemID) · \(cacheHit ? "缓存命中" : "首次加载")"
        if item.status == .failed { return heading + "\n视频加载失败 · 显示默认背景" }
        let time = player.currentTime()
        if pendingSeek == nil, backdrop.videoLayer.isReadyForDisplay, time.seconds.isFinite {
            let buffered = item.loadedTimeRanges
                .map(\.timeRangeValue)
                .filter { $0.containsTime(time) }
                .map { $0.end.seconds - time.seconds }
                .filter(\.isFinite)
                .max() ?? 0
            return heading + String(format: "\n视频 %.1fs\n前向缓冲 %.1fs", time.seconds, buffered)
        }
        return heading + "\n视频加载中"
    }
}

@MainActor
protocol RoomPlaybackAttaching: AnyObject {
    func attach(_ resource: RoomPlaybackResource, in room: SessionID, to host: UIView)
}

final class RoomPlaybackService: RoomPlaybackAttaching, Service {
    private var session: SessionID?

    func start(in session: SessionID) {
        self.session = session
    }

    func stop() {
        session = nil
    }

    func attach(_ resource: RoomPlaybackResource, in room: SessionID, to host: UIView) {
        precondition(room == session)
        let backdrop = resource.backdrop
        guard backdrop.superview !== host else { return }
        backdrop.frame = host.bounds
        backdrop.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.insertSubview(backdrop, at: 0)
    }
}

extension Services {
    var roomPlayback: ServiceEntry<any RoomPlaybackAttaching> { service() }

    func registerRoomPlaybackService() {
        roomPlayback.register { RoomPlaybackService() }.scope(.cached)
    }
}
