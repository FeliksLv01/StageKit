import PageComponentKit

@MainActor
protocol PreviewCountdown: AnyObject {
    var duration: Double { get }
    var canAdvance: (() -> Bool)? { get set }
    var onUpdate: ((Double?) -> Void)? { get set }
    var onFinish: (() -> Void)? { get set }
    func reset(enabled: Bool)
}

final class PreviewCountdownService: PreviewCountdown, PageService {
    let duration = 5.0

    var canAdvance: (() -> Bool)?
    var onUpdate: ((Double?) -> Void)?
    var onFinish: (() -> Void)?

    private var task: Task<Void, Never>?

    func start(in session: PageSessionID) { stop() }

    func stop() {
        task?.cancel()
        task = nil
        onUpdate?(nil)
    }

    func reset(enabled: Bool = true) {
        stop()
        guard enabled else { return }
        let duration = duration
        onUpdate?(duration)

        task = Task { [weak self] in
            var remaining = duration
            var previous = ContinuousClock.now

            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .milliseconds(50))
                } catch {
                    return
                }
                guard let self, !Task.isCancelled else { return }

                let now = ContinuousClock.now
                let interval = previous.duration(to: now).components
                previous = now
                guard canAdvance?() == true else { continue }
                let elapsed = Double(interval.seconds) + Double(interval.attoseconds) / 1e18
                remaining = max(0, remaining - elapsed)
                onUpdate?(remaining)

                if remaining == 0 {
                    task = nil
                    onFinish?()
                    return
                }
            }
        }
    }
}

extension PageServices {
    var previewCountdown: PageServiceEntry<any PreviewCountdown> { service() }

    func registerPreviewCountdownService() {
        previewCountdown.register { PreviewCountdownService() }.scope(.unique)
    }
}
