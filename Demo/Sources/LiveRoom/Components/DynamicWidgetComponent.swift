import PageComponentKit
import UIKit

@PageComponent
final class DynamicWidgetComponent {
    private lazy var label = {
        let label = RoomStyle.label(size: 12, weight: .bold)
        label.textColor = RoomStyle.background
        label.textAlignment = .center
        label.backgroundColor = RoomStyle.accent
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.accessibilityIdentifier = "room.dynamic-widget"
        label.text = "动态浮层  \(DemoID.make())"
        return label
    }()

    private lazy var widthConstraint = label.widthAnchor.constraint(equalToConstant: 122)
    private lazy var heightConstraint = label.heightAnchor.constraint(equalToConstant: 34)

    func update(_ state: RoomState) {
        let bottom = state.activity.widgetAtBottom
        widthConstraint.constant = bottom ? 152 : 122
        heightConstraint.constant = bottom ? 46 : 34
        widthConstraint.isActive = true
        heightConstraint.isActive = true
    }

    func makeView() -> UILabel { label }
}
