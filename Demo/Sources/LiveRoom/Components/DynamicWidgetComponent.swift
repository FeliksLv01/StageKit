import PageComponentKit
import UIKit

@PageComponent
final class DynamicWidgetComponent {
    typealias State = RoomState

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

    func makeView() -> UILabel { label }
}
