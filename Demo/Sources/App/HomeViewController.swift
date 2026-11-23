import UIKit

@MainActor
final class HomeViewController: UIViewController {
    private let openLiveTab: () -> Void

    private lazy var titleLabel = {
        let label = RoomStyle.label("直播间架构演示", size: 34, weight: .bold)
        label.numberOfLines = 0
        return label
    }()
    private lazy var detailsLabel = {
        let label = RoomStyle.label("在「直播」Tab 上下滑动切房，倒计时结束后会自动进入全屏直播间。", size: 16)
        label.textColor = RoomStyle.secondary
        label.numberOfLines = 0
        return label
    }()
    private lazy var liveButton = RoomStyle.button("打开直播 Tab", id: "home.live", primary: true) { [weak self] in
        self?.openLiveTab()
    }

    init(openLiveTab: @escaping () -> Void) {
        self.openLiveTab = openLiveTab
        super.init(nibName: nil, bundle: nil)
        tabBarItem = UITabBarItem(title: "首页", image: UIImage(systemName: "house"), tag: 0)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = RoomStyle.background
        let content = RoomStyle.stack([titleLabel, detailsLabel, liveButton], spacing: 18)
        content.setCustomSpacing(28, after: detailsLabel)
        content.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            content.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            content.centerYAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerYAnchor),
        ])
    }
}
