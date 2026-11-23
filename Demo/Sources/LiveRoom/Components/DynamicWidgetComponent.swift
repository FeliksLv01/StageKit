import PageComponentKit
import UIKit

@PageComponent("dynamic-widget")
final class DynamicWidgetComponent {
    private lazy var label = {
        let label = RoomStyle.label(size: 12, weight: .bold)
        label.textColor = RoomStyle.background
        label.textAlignment = .center
        label.backgroundColor = RoomStyle.accent
        label.layer.cornerRadius = 10
        label.clipsToBounds = true
        label.accessibilityIdentifier = "room.dynamic-widget"
        return label
    }()
    private lazy var width = label.widthAnchor.constraint(equalToConstant: 122)
    private lazy var height = label.heightAnchor.constraint(equalToConstant: 34)
    private let instanceID = DemoID.make()

    func update(_ state: RoomState) {
        guard let size = state.layout.widgetSize else { return }
        width.constant = size.width
        height.constant = size.height
        label.text = "动态浮层  \(instanceID)"
        NSLayoutConstraint.activate([width, height])
    }

    func makeView() -> UIView { label }
}
