import Combine
import StageKit

enum RoomGift {
    case flower

    var announcement: String {
        switch self {
        case .flower: "送出了一朵小花 🌷"
        }
    }

    var effectResource: String {
        switch self {
        case .flower: "GiftFlower"
        }
    }
}

struct RoomGiftEvent {
    let session: SessionID
    let gift: RoomGift
}

@MainActor
protocol RoomGifting: AnyObject {
    var sentGifts: AnyPublisher<RoomGiftEvent, Never> { get }
    func send(_ gift: RoomGift)
}

final class RoomGiftService: RoomGifting, Service {
    private var session: SessionID?
    private let subject = PassthroughSubject<RoomGiftEvent, Never>()

    var sentGifts: AnyPublisher<RoomGiftEvent, Never> {
        subject.eraseToAnyPublisher()
    }

    func start(in session: SessionID) {
        self.session = session
    }

    func stop() {
        session = nil
    }

    func send(_ gift: RoomGift) {
        guard let session else { return }
        subject.send(RoomGiftEvent(session: session, gift: gift))
    }
}

extension Services {
    var roomGifting: ServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { RoomGiftService() }.scope(.shared)
    }
}
