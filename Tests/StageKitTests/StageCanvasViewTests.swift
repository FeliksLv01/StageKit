#if canImport(UIKit)
import StageKit
import Testing
import UIKit

private struct HostState {
    var reverse = false
    var visible = true
    var trailing = true
}

@MainActor
private enum LifecycleLog {
    static var events: [String] = []
}

@Component
@MainActor
private final class Title {
    typealias State = HostState
    lazy var view: UILabel = {
        LifecycleLog.events.append("title.view")
        let label = UILabel()
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(equalToConstant: 80),
            label.heightAnchor.constraint(equalToConstant: 24),
        ])
        return label
    }()

    func bind(_ context: Context<HostState>) { LifecycleLog.events.append("title.bind") }
    func unbind() { LifecycleLog.events.append("title.unbind") }
    func willMount() { LifecycleLog.events.append("title.willMount") }
    func didMount() { LifecycleLog.events.append("title.didMount") }
    func willUnmount() { LifecycleLog.events.append("title.willUnmount") }
    func didUnmount() { LifecycleLog.events.append("title.didUnmount") }
    func willAppear(_ animated: Bool) { LifecycleLog.events.append("title.willAppear") }
    func didAppear(_ animated: Bool) { LifecycleLog.events.append("title.didAppear") }
    func willDisappear(_ animated: Bool) { LifecycleLog.events.append("title.willDisappear") }
    func didDisappear(_ animated: Bool) { LifecycleLog.events.append("title.didDisappear") }
    func didLayout() { LifecycleLog.events.append("title.didLayout") }
}

@Component
@MainActor
private final class Action {
    typealias State = HostState
    lazy var view: UIButton = {
        let button = UIButton()
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 60),
            button.heightAnchor.constraint(equalToConstant: 24),
        ])
        return button
    }()
}

@MainActor
private struct HostPage: Stage {
    typealias Content = UIView
    typealias State = HostState

    func registerComponents(in registry: Registry) {
        registry.register(Title.self)
        registry.register(Action.self)
    }

    @ComponentListBuilder
    static func components(for state: HostState) -> [ComponentID]? {
        if state.visible {
            if state.reverse { Action.id }
            Title.id
            if !state.reverse { Action.id }
        }
    }
}

@MainActor
private final class FlatAutoLayout: StageLayout {
    private var rules: [NSLayoutConstraint] = []

    func update(in ctx: StageLayoutContext<HostState>) {
        NSLayoutConstraint.deactivate(rules)
        rules.removeAll()
        guard let state = ctx.state else { return }

        var topAnchor = ctx.canvas.topAnchor
        var spacing: CGFloat = 8
        for id in ctx.componentIDs {
            guard let view = ctx.view(for: id) else { continue }
            view.translatesAutoresizingMaskIntoConstraints = false
            rules.append(view.topAnchor.constraint(equalTo: topAnchor, constant: spacing))
            if state.trailing {
                rules.append(view.trailingAnchor.constraint(equalTo: ctx.canvas.trailingAnchor, constant: -10))
            } else {
                rules.append(view.leadingAnchor.constraint(equalTo: ctx.canvas.leadingAnchor, constant: 10))
            }
            topAnchor = view.bottomAnchor
            spacing = 6
        }
        NSLayoutConstraint.activate(rules)
    }

    func teardown(in ctx: StageLayoutContext<HostState>) {
        NSLayoutConstraint.deactivate(rules)
        rules.removeAll()
    }
}

@MainActor
private final class PureFrameLayout: StageLayout {
    func layoutSubviews(in ctx: StageLayoutContext<HostState>) {
        var y: CGFloat = 20
        for id in ctx.componentIDs {
            guard let view = ctx.view(for: id) else { continue }
            view.translatesAutoresizingMaskIntoConstraints = true
            view.frame = CGRect(x: 16, y: y, width: 100, height: 30)
            y += 40
        }
    }
}

@Suite(.serialized)
@MainActor
struct StageCanvasTests {
    @Test func canvasKeepsFlatHierarchySupportsHotSwappingLayoutsAndDrivesLifecycle() throws {
        LifecycleLog.events = []
        let canvas = StageCanvas<HostPage>(frame: CGRect(x: 0, y: 0, width: 320, height: 500), layout: FlatAutoLayout())
        let runtime = try StageRuntime(HostPage())

        try runtime.apply(.init(), session: "A")
        #expect(LifecycleLog.events == ["title.bind"])

        LifecycleLog.events = []
        canvas.attach(to: runtime)
        #expect(LifecycleLog.events == ["title.view", "title.willMount", "title.didMount"])

        let titleView = try #require(runtime.view(for: Title.self))
        let actionView = try #require(runtime.view(for: Action.self))
        #expect(canvas.subviews == [titleView, actionView])

        canvas.layoutIfNeeded()
        #expect(titleView.frame == CGRect(x: 230, y: 8, width: 80, height: 24))
        #expect(actionView.frame == CGRect(x: 250, y: 38, width: 60, height: 24))

        // Reordering and state-driven layout changes reuse the exact same views.
        try runtime.apply(.init(reverse: true, trailing: false), session: "A")
        canvas.layoutIfNeeded()
        #expect(canvas.subviews == [actionView, titleView])
        #expect(actionView.frame == CGRect(x: 10, y: 8, width: 60, height: 24))
        #expect(titleView.frame == CGRect(x: 10, y: 38, width: 80, height: 24))

        // Hot-swapping to a pure Frame layout reuses views without recreating them.
        canvas.layout = PureFrameLayout()
        canvas.layoutIfNeeded()
        #expect(actionView.frame == CGRect(x: 16, y: 20, width: 100, height: 30))
        #expect(titleView.frame == CGRect(x: 16, y: 60, width: 100, height: 30))

        // External container escape hatch mounts into external view.
        let external = UIView(frame: CGRect(x: 0, y: 0, width: 100, height: 40))
        canvas.registerExternalContainer(external, for: Action.self)
        #expect(actionView.superview === external)
        #expect(canvas.subviews == [titleView])

        canvas.unregisterExternalContainer(for: Action.id)
        #expect(actionView.superview === canvas)

        // Removing from layout triggers unmount and unbind.
        LifecycleLog.events = []
        try runtime.apply(.init(visible: false), session: "A")
        #expect(LifecycleLog.events == ["title.willUnmount", "title.didUnmount", "title.unbind"])
        #expect(canvas.subviews.isEmpty)
    }

    @Test func hostingViewControllerForwardsAppearanceAutomatically() throws {
        LifecycleLog.events = []
        let runtime = try StageRuntime(HostPage())
        try runtime.apply(.init(), session: "A")

        let vc = StageViewController(runtime: runtime, layout: FlatAutoLayout())
        vc.loadViewIfNeeded()
        LifecycleLog.events = []

        vc.viewWillAppear(false)
        vc.viewDidAppear(false)
        vc.viewWillDisappear(false)
        vc.viewDidDisappear(false)

        #expect(LifecycleLog.events == [
            "title.willAppear",
            "title.didAppear",
            "title.willDisappear",
            "title.didDisappear",
        ])
    }
}
#endif
