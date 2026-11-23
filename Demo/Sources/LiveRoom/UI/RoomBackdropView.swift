import AVFoundation
import UIKit

final class RoomBackdropView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    private var currentKind: RoomKind?

    lazy var videoLayer = {
        let layer = AVPlayerLayer()
        layer.videoGravity = .resizeAspectFill
        layer.opacity = 0
        return layer
    }()

    init(kind: RoomKind) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        update(kind: kind)
        layer.addSublayer(videoLayer)
    }

    func update(kind: RoomKind) {
        guard currentKind != kind else { return }
        currentKind = kind
        let colors: [UIColor] = switch kind {
        case .video: [UIColor(red: 0.22, green: 0.16, blue: 0.30, alpha: 1), UIColor(red: 0.44, green: 0.25, blue: 0.30, alpha: 1)]
        case .voice: [UIColor(red: 0.06, green: 0.17, blue: 0.22, alpha: 1), UIColor(red: 0.13, green: 0.32, blue: 0.36, alpha: 1)]
        case .party: [UIColor(red: 0.23, green: 0.12, blue: 0.20, alpha: 1), UIColor(red: 0.43, green: 0.23, blue: 0.16, alpha: 1)]
        }
        if let gradient = layer as? CAGradientLayer {
            gradient.colors = (colors + [RoomStyle.background]).map(\.cgColor)
            gradient.locations = [0, 0.48, 1]
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        videoLayer.frame = bounds
        CATransaction.commit()
    }
}

final class RoomScrimView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    init() {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        if let gradient = layer as? CAGradientLayer {
            gradient.colors = [0.72, 0.54, 0, 0.06, 0.61, 0.92].map { UIColor.black.withAlphaComponent($0).cgColor }
            gradient.locations = [0, 0.18, 0.36, 0.55, 0.83, 1]
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }
}
