import PageComponentKit

@MainActor
protocol RoomChatSimulating: AnyObject {
    func start(in room: Room, onMessages: @escaping ([RoomMessage]) -> Void)
    func stop()
}

final class RoomChatSimulation: RoomChatSimulating, PageService {
    func start(in session: PageSessionID) {}

    private var task: Task<Void, Never>?

    private static let viewers = [
        "海盐汽水", "小岛来信", "夏夜回声", "一杯乌龙", "木棉", "夜航员",
        "橘子树", "晚风", "梨子罐头", "十点半", "小麦", "翻面唱片",
        "下班了", "月光便利店", "柠檬气泡", "拾音机", "山雀", "多云转晴",
    ]

    private static let commonLines = [
        "刚进来，晚上好", "耳机党报到", "这段我想再听一遍", "这个版本哪里能听",
        "屏幕前一起摇头的举个手", "午休错过了，晚上来补", "路过就停下来了",
        "刚好赶上这段", "我把音量调大了", "一边洗碗一边听", "今天也来打卡",
        "有朋友和我一样躺着听吗", "终于找到同好", "我来晚了，前面唱什么了",
        "下一首预告一下嘛", "关灯听刚刚好", "声音好有辨识度", "已经舍不得退出了",
        "给朋友转发了", "这一段可以循环", "想听慢一点的歌",
    ]

    isolated deinit { task?.cancel() }

    func start(in room: Room, onMessages: @escaping ([RoomMessage]) -> Void) {
        stop()
        let lines = Self.commonLines + Self.lines(for: room.kind)
        task = Task {
            var viewers = Self.viewers.shuffled()
            var comments = lines.shuffled()
            var arrival = 0
            var batch = 0

            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(250))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }

                let count = batch % 4 == 2 ? 2 : 1
                var messages: [RoomMessage] = []
                for _ in 0..<count {
                    if arrival > 0, arrival.isMultiple(of: viewers.count) { viewers.shuffle() }
                    if arrival > 0, arrival.isMultiple(of: comments.count) { comments.shuffle() }
                    messages.append(RoomMessage(
                        sender: viewers[arrival % viewers.count],
                        text: comments[arrival % comments.count]
                    ))
                    arrival += 1
                }
                onMessages(messages)
                batch += 1
            }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
    }

    private static func lines(for kind: RoomKind) -> [String] {
        switch kind {
        case .video:
            ["刚才的吉他前奏好听", "镜头切过来的时候真有现场感", "这首的副歌我会唱", "可以再弹一遍间奏吗"]
        case .voice:
            ["电台声音好近", "想聊今天的选题", "谁在排队上麦", "在回家路上听电台"]
        case .party:
            ["下一轮我也想点歌", "谁点的这首，好会选", "投票给经典老歌", "大家一起唱副歌"]
        }
    }
}

extension PageServices {
    var roomMessages: PageServiceEntry<any RoomChatSimulating> { service() }

    func registerRoomChatSimulation() {
        roomMessages.register { RoomChatSimulation() }.scope(.cached)
    }
}
