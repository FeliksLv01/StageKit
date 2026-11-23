import AVFoundation
import Foundation
import PageComponentKit

final class RoomPlaybackCache {
    struct Key: Equatable {
        let room: PageSessionID
        let url: URL
    }

    struct Media {
        let key: Key
        let item: AVPlayerItem
        let id: String
        let resumeTime: CMTime?
    }

    private struct Entry {
        let media: Media
        let expiresAt: ContinuousClock.Instant
    }

    private let capacity = 2
    private let lifetime: Duration = .seconds(45)
    private var entries: [Entry] = []

    func take(_ key: Key) -> Media? {
        removeExpired()
        guard let index = entries.firstIndex(where: { $0.media.key == key }) else { return nil }
        let media = entries.remove(at: index).media
        return media.item.status == .failed ? nil : media
    }

    func store(_ media: Media) {
        removeExpired()
        entries.removeAll { $0.media.key == media.key }
        entries.append(Entry(media: media, expiresAt: ContinuousClock.now.advanced(by: lifetime)))
        if entries.count > capacity { entries.removeFirst() }
    }

    func removeAll() {
        entries.removeAll()
    }

    private func removeExpired() {
        let now = ContinuousClock.now
        entries.removeAll { $0.expiresAt <= now }
    }
}
