import Foundation
import PageComponentKit

enum RoomKind: String {
    case video = "视频"
    case voice = "语音"
    case party = "派对"
}

enum RoomMode {
    case preview
    case full
}

struct RoomMessage: Equatable {
    let id: String
    let sender: String
    let text: String

    init(id: String = UUID().uuidString, sender: String, text: String) {
        self.id = id
        self.sender = sender
        self.text = text
    }
}

struct Room {
    let id: PageSessionID
    let title: String
    let host: String
    let kind: RoomKind
    let audience: Int
    let heat: String
    let rank: Int

    var seedMessages: [RoomMessage] {
        [
            RoomMessage(id: "welcome", sender: host, text: "晚上好，今天想听什么？"),
            RoomMessage(id: "arrival", sender: "汽水电台", text: "来啦！"),
            RoomMessage(id: "first-reaction", sender: "小岛来信", text: kind == .party ? "我想点一首老歌" : "刚好赶上这一段"),
        ]
    }
}

enum RoomMediaSamples {
    static let bigBuckBunny = URL(string: "https://test-streams.mux.dev/x36xhzz/x36xhzz.m3u8")!
    static let sintel = URL(string: "https://media.w3.org/2010/05/sintel/trailer.mp4")!
    static let tearsOfSteel = URL(string: "https://demo.unified-streaming.com/k8s/features/stable/video/tears-of-steel/tears-of-steel.ism/.m3u8")!

    static func defaultURL(for kind: RoomKind) -> URL {
        switch kind {
        case .video: bigBuckBunny
        case .voice: sintel
        case .party: tearsOfSteel
        }
    }
}

struct RoomActivity {
    private(set) var messages: [RoomMessage] = []
    var simulatesChat = true
    var linked = false
    var usesDynamicLayout = false
    var showsWidget = false
    var widgetAtBottom = false
    var mediaURL: URL?

    mutating func append(_ message: RoomMessage) {
        append(contentsOf: [message])
    }

    mutating func append(contentsOf incoming: [RoomMessage]) {
        messages.append(contentsOf: incoming)
        let overflow = messages.count - 48
        if overflow > 0 { messages.removeFirst(overflow) }
    }
}

@MainActor
final class RoomStore {
    let rooms = [
        Room(id: "101", title: "今晚听现场", host: "小满", kind: .video, audience: 1286, heat: "8.6 万", rank: 3),
        Room(id: "102", title: "深夜电台", host: "阿屿", kind: .voice, audience: 426, heat: "2.4 万", rank: 12),
        Room(id: "103", title: "朋友点歌局", host: "林夕", kind: .party, audience: 873, heat: "5.2 万", rank: 7),
    ]

    private var activities: [PageSessionID: RoomActivity] = [:]

    func activity(for room: Room) -> RoomActivity {
        activities[room.id, default: initialActivity(for: room)]
    }

    private func initialActivity(for room: Room) -> RoomActivity {
        RoomActivity(mediaURL: RoomMediaSamples.defaultURL(for: room.kind))
    }

    func update(_ room: Room, _ change: (inout RoomActivity) -> Void) {
        change(&activities[room.id, default: initialActivity(for: room)])
    }
}

struct RoomState {
    let index: Int
    let count: Int
    let room: Room
    let mode: RoomMode
    let activity: RoomActivity
    let playback: RoomPlaybackResource
}

extension RoomKind {
    var widget: (title: String, symbol: String, detail: String) {
        switch self {
        case .video: ("今夜歌单", "music.note.list", "慢慢喜欢你\n路过人间\n当你")
        case .voice: ("电台话题", "quote.bubble.fill", "今晚的话题\n\n哪一首歌最适合回家的路上？")
        case .party: ("点歌排行", "sparkles", "01  遇见\n02  白色风车\n03  晚安")
        }
    }
}
