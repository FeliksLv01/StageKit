#if canImport(UIKit)
import PageComponentKit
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

@PageComponent
@MainActor
private final class Title {
    typealias State = HostState
    private lazy var label = {
        LifecycleLog.events.append("title.makeView")
        let label = UILabel()
        NSLayoutConstraint.activate([
            label.widthAnchor.constraint(equalToConstant: 80),
            label.heightAnchor.constraint(equalToConstant: 24),
        ])
        return label
    }()

    func bind(_ context: PageContext<HostState>) { LifecycleLog.events.append("title.bind") }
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
    func makeView() -> UILabel { label }
}

@PageComponent
@MainActor
private final class Action {
    typealias State = HostState
    private lazy var button = {
        let button = UIButton()
        NSLayoutConstraint.activate([
            button.widthAnchor.constraint(equalToConstant: 60),
            button.heightAnchor.constraint(equalToConstant: 24),
        ])
        return button
    }()
    func makeView() -> UIButton { button }
}

@MainActor
private struct HostPage: PageDefinition {
    typealias Content = UIView
    typealias State = HostState

    func registerComponents(in registry: Registry) {
        registry.register(Title.self)
        registry.register(Action.self)
    }

    @PageLayoutBuilder
    static func layout(for state: HostState) -> PageLayoutNode {
        if state.visible {
            PageVStack(alignment: state.trailing ? .trailing : .leading, spacing: 6) {
                if state.reverse { Action.node() }
                Title.node()
                if !state.reverse { Action.node() }
            }
            .padding(top: 8, leading: 10, bottom: 8, trailing: 10)
        }
    }
}

@Suite(.serialized)
@MainActor
struct PageLayoutHostTests {
    @Test func canvasKeepsFlatHierarchyAndDrivesLifecycleAutomatically() throws {
        LifecycleLog.events = []
        let canvas = PageCanvasView<HostPage>(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        let runtime = try PageRuntime(HostPage())

        try runtime.apply(.init(), session: "A")
        #expect(LifecycleLog.events == ["title.bind"])

        LifecycleLog.events = []
        canvas.attach(to: runtime)
        #expect(LifecycleLog.events == ["title.makeView", "title.willMount", "title.didMount"])

        // Flat hierarchy: no intermediate UIStackView or wrapper views.
        let titleView = try #require(runtime.view(for: Title.self))
        let actionView = try #require(runtime.view(for: Action.self))
        #expect(canvas.subviews == [titleView, actionView])

        canvas.layoutIfNeeded()
        #expect(titleView.frame == CGRect(x: 230, y: 8, width: 80, height: 24))
        #expect(actionView.frame == CGRect(x: 250, y: 38, width: 60, height: 24))

        // Reordering and alignment changes reuse the exact same views.
        try runtime.apply(.init(reverse: true, trailing: false), session: "A")
        canvas.layoutIfNeeded()
        #expect(canvas.subviews == [actionView, titleView])
        #expect(actionView.frame == CGRect(x: 10, y: 8, width: 60, height: 24))
        #expect(titleView.frame == CGRect(x: 10, y: 38, width: 80, height: 24))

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
        let runtime = try PageRuntime(HostPage())
        try runtime.apply(.init(), session: "A")

        let vc = PageHostingViewController(runtime: runtime)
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
