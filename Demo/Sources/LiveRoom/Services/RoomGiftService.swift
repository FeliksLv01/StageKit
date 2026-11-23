import Combine
import PageComponentKit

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
    let session: PageSessionID
    let gift: RoomGift
}

@MainActor
protocol RoomGifting: AnyObject {
    var sentGifts: AnyPublisher<RoomGiftEvent, Never> { get }
    func send(_ gift: RoomGift)
}

final class RoomGiftService: RoomGifting, PageService {
    private var session: PageSessionID?
    private let subject = PassthroughSubject<RoomGiftEvent, Never>()

    var sentGifts: AnyPublisher<RoomGiftEvent, Never> {
        subject.eraseToAnyPublisher()
    }

    func start(in session: PageSessionID) {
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

extension PageServices {
    var roomGifting: PageServiceEntry<any RoomGifting> { service() }

    func registerRoomGiftService() {
        roomGifting.register { RoomGiftService() }.scope(.shared)
    }
}
