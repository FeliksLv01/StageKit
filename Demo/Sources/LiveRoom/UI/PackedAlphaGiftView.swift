import AVFoundation
import CoreImage
import UIKit

final class PackedAlphaGiftView: UIView {
    private lazy var context = CIContext(options: [.workingColorSpace: NSNull(), .cacheIntermediates: false])
    private var player: AVPlayer?
    private var output: AVPlayerItemVideoOutput?
    private var displayLink: CADisplayLink?
    private var endObserver: NSObjectProtocol?

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        isOpaque = false
        alpha = 0
        layer.contentsGravity = .resizeAspect
        accessibilityIdentifier = "room.gift-effect"
        accessibilityLabel = "礼物动效播放中"
        accessibilityTraits = .image
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window == nil { stop() }
    }

    func play(_ url: URL) {
        stop()

        let item = AVPlayerItem(url: url)
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        output.suppressesPlayerRendering = true
        item.add(output)
        self.output = output

        let player = AVPlayer(playerItem: item)
        player.isMuted = true
        self.player = player
        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main
        ) { [weak self, weak player] _ in
            Task { @MainActor [weak self, weak player] in
                if let self, let player, self.player === player { stop() }
            }
        }

        let displayLink = CADisplayLink(target: self, selector: #selector(drawFrame(_:)))
        displayLink.preferredFrameRateRange = CAFrameRateRange(minimum: 24, maximum: 30)
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
        player.play()
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        player?.pause()
        player = nil
        output = nil
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        endObserver = nil
        layer.contents = nil
        alpha = 0
        isAccessibilityElement = false
    }

    @objc private func drawFrame(_ link: CADisplayLink) {
        guard let player, let item = player.currentItem, let output else { return }
        let reachedEnd = item.duration.isNumeric && CMTimeCompare(player.currentTime(), item.duration) >= 0
        if item.status == .failed || reachedEnd {
            stop()
            return
        }

        let time = output.itemTime(forHostTime: link.targetTimestamp)
        guard output.hasNewPixelBuffer(forItemTime: time) else { return }
        if #available(iOS 26.0, *) {
            output.pixelBufferAndDisplayTime(forItemTime: time).pixelBuffer?.withUnsafeBuffer { draw($0) }
        } else {
            drawLegacyFrame(from: output, at: time)
        }
    }

    @available(iOS, obsoleted: 26.0)
    private func drawLegacyFrame(from output: AVPlayerItemVideoOutput, at time: CMTime) {
        if let buffer = output.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) {
            draw(buffer)
        }
    }

    private func draw(_ buffer: CVPixelBuffer) {
        let frame = CIImage(cvPixelBuffer: buffer)
        let extent = frame.extent
        let halfWidth = extent.width / 2
        let region = CGRect(x: 0, y: 0, width: halfWidth, height: extent.height)
        let colors = frame.cropped(to: region)
        let mask = frame.cropped(to: region.offsetBy(dx: halfWidth, dy: 0))
            .transformed(by: CGAffineTransform(translationX: -halfWidth, y: 0))
        let composite = colors.applyingFilter("CIBlendWithMask", parameters: [
            kCIInputBackgroundImageKey: CIImage(color: .clear).cropped(to: region),
            kCIInputMaskImageKey: mask,
        ])
        guard let image = context.createCGImage(composite, from: region) else { return }
        layer.contents = image
        if alpha == 0 {
            alpha = 1
            isAccessibilityElement = true
        }
    }
}
