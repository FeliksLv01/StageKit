import UIKit

final class PreviewEntranceView: UIButton {
    weak var countdown: PreviewCountdownService?
    var canAdvance: (() -> Bool)?
    var onEnter: (() -> Void)?

    private var fillFraction: CGFloat = 0

    private lazy var waveMask = CAShapeLayer()
    private lazy var fill = {
        let layer = CAGradientLayer()
        layer.colors = [
            RoomStyle.accent.withAlphaComponent(0.12).cgColor,
            RoomStyle.accent.withAlphaComponent(0.34).cgColor,
            RoomStyle.accent.withAlphaComponent(0.50).cgColor,
        ]
        layer.startPoint = CGPoint(x: 0, y: 0.5)
        layer.endPoint = CGPoint(x: 1, y: 0.5)
        layer.mask = waveMask
        return layer
    }()
    private lazy var waveEdge = {
        let layer = CAShapeLayer()
        layer.fillColor = nil
        layer.strokeColor = RoomStyle.accent.withAlphaComponent(0.72).cgColor
        layer.lineWidth = 1
        return layer
    }()

    init() {
        super.init(frame: .zero)
        layer.backgroundColor = UIColor(white: 0.06, alpha: 0.86).cgColor
        layer.cornerCurve = .continuous
        layer.cornerRadius = 17
        layer.borderWidth = 1
        layer.borderColor = RoomStyle.accent.withAlphaComponent(0.34).cgColor
        layer.masksToBounds = true
        layer.insertSublayer(fill, at: 0)
        layer.insertSublayer(waveEdge, above: fill)

        var appearance = UIButton.Configuration.plain()
        appearance.title = "进入直播间"
        appearance.image = UIImage(systemName: "play.fill")
        appearance.imagePadding = 8
        appearance.titleAlignment = .center
        appearance.baseForegroundColor = .white
        appearance.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)
        appearance.contentInsets = .zero
        appearance.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = .systemFont(ofSize: 16, weight: .bold)
            return attributes
        }
        appearance.subtitleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = .systemFont(ofSize: 11, weight: .semibold)
            return attributes
        }
        configuration = appearance
        addAction(UIAction { [weak self] _ in self?.onEnter?() }, for: .touchUpInside)
        accessibilityIdentifier = "room.enter"
        accessibilityLabel = "进入直播间"
        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 192),
            heightAnchor.constraint(equalToConstant: 56),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        updateWave()
    }

    func setRemaining(_ remaining: Double?) {
        fillFraction = remaining.map { CGFloat(1 - $0 / PreviewCountdownService.duration) } ?? 0
        updateWave()

        let seconds = remaining.map { Int(ceil($0)) }
        let subtitle = seconds.map { "\($0)s 后自动进入" }
        if configuration?.subtitle != subtitle {
            configuration?.subtitle = subtitle
            accessibilityValue = seconds.map { "\($0) 秒后自动进入" }
        }
    }

    private func updateWave() {
        let width = bounds.width
        let height = bounds.height
        guard width > 0, height > 0 else { return }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        fill.frame = bounds
        waveMask.frame = fill.bounds
        waveEdge.frame = bounds
        guard fillFraction > 0 else {
            waveMask.path = nil
            waveEdge.path = nil
            return
        }

        let front = fillFraction * width
        let amplitude: CGFloat = UIAccessibility.isReduceMotionEnabled ? 0 : min(3, front, width - front)
        let phase = fillFraction * .pi * 5
        let filledPath = CGMutablePath()
        let edgePath = CGMutablePath()
        filledPath.move(to: .zero)
        for step in 0...16 {
            let position = CGFloat(step) / 16
            let point = CGPoint(
                x: front + amplitude * sin(position * 2 * .pi + phase),
                y: position * height
            )
            filledPath.addLine(to: point)
            if step == 0 {
                edgePath.move(to: point)
            } else {
                edgePath.addLine(to: point)
            }
        }
        filledPath.addLine(to: CGPoint(x: 0, y: height))
        filledPath.closeSubpath()
        waveMask.path = filledPath
        waveEdge.path = edgePath
    }
}
