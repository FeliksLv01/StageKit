import UIKit

enum DemoID {
    static func make() -> String {
        String(UUID().uuidString.prefix(5))
    }
}

@MainActor
enum RoomStyle {
    static let background = UIColor(red: 0.07, green: 0.07, blue: 0.10, alpha: 1)
    static let panel = UIColor(red: 0.13, green: 0.13, blue: 0.18, alpha: 1)
    static let accent = UIColor(red: 0.67, green: 0.96, blue: 0.86, alpha: 1)
    static let overlay = UIColor(white: 0.06, alpha: 0.68)
    static let secondary = UIColor(white: 0.76, alpha: 1)

    static func label(_ text: String = "", size: CGFloat, weight: UIFont.Weight = .regular) -> UILabel {
        let label = UILabel()
        label.text = text
        label.textColor = .white
        label.font = .systemFont(ofSize: size, weight: weight)
        return label
    }

    static func stack(_ views: [UIView] = [], spacing: CGFloat = 8, axis: NSLayoutConstraint.Axis = .vertical) -> UIStackView {
        let stack = UIStackView(arrangedSubviews: views)
        stack.axis = axis
        stack.spacing = spacing
        return stack
    }

    static func pin(_ child: UIView, to parent: UIView) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: parent.topAnchor),
            child.bottomAnchor.constraint(equalTo: parent.bottomAnchor),
            child.leadingAnchor.constraint(equalTo: parent.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: parent.trailingAnchor),
        ])
    }

    static func overlayButton(
        _ title: String? = nil,
        symbol: String,
        label: String,
        id: String,
        accented: Bool = false,
        action: (() -> Void)? = nil
    ) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.image = UIImage(systemName: symbol)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: title == nil ? 17 : 13, weight: .semibold)
        configuration.imagePadding = 6
        configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: title == nil ? 8 : 12, bottom: 0, trailing: title == nil ? 8 : 12)
        configuration.baseForegroundColor = accented ? RoomStyle.background : .white
        configuration.baseBackgroundColor = accented ? accent : overlay
        configuration.background.cornerRadius = 15
        configuration.cornerStyle = .fixed
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = .systemFont(ofSize: 13, weight: .semibold)
            return attributes
        }
        let primaryAction = action.map { handler in UIAction { _ in handler() } }
        let button = UIButton(configuration: configuration, primaryAction: primaryAction)
        button.accessibilityIdentifier = id
        button.accessibilityLabel = label
        button.heightAnchor.constraint(equalToConstant: 44).isActive = true
        return button
    }

    static func button(_ title: String, id: String, primary: Bool = false, action: @escaping () -> Void) -> UIButton {
        var configuration = UIButton.Configuration.filled()
        configuration.title = title
        configuration.baseForegroundColor = primary ? background : .white
        configuration.baseBackgroundColor = primary ? accent : panel
        configuration.cornerStyle = .medium
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
            var attributes = incoming
            attributes.font = .systemFont(ofSize: 13, weight: .semibold)
            return attributes
        }
        let button = UIButton(configuration: configuration, primaryAction: UIAction { _ in action() })
        button.accessibilityIdentifier = id
        button.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        return button
    }
}
