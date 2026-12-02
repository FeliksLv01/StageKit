import StageKit
import UIKit

@Component
final class DynamicWidgetComponent {
    lazy var view: UILabel = {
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

    static func isActive(in store: Store) -> Bool {
        guard let state = store.session.roomState else { return false }
        return state.mode == .full && state.activity.usesDynamicLayout && state.activity.showsWidget
    }
}
