#if canImport(UIKit)
import PageComponentKit
import Testing
import UIKit

private enum Area: Hashable { case top, bottom, overlay, row, frameBased }

private struct HostState {
    var area: Area = .top
    var reverse = false
    var visible = true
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

@PageManifest(Title.self, Action.self)
@MainActor
private struct HostPage {
    typealias Content = UIView
    typealias State = HostState

    @PageLayoutBuilder<Area>
    static func layout(for state: HostState) -> [PagePlacement<Area>] {
        if state.visible {
            if state.reverse { Action.place(in: state.area) }
            Title.place(in: state.area)
            if !state.reverse { Action.place(in: state.area) }
        }
    }
}

@MainActor
private final class TestCanvas: UIView {
    private(set) lazy var topStack: PagePassThroughStackView = {
        let stack = PagePassThroughStackView(axis: .vertical, spacing: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private(set) lazy var bottomStack: PagePassThroughStackView = {
        let stack = PagePassThroughStackView(axis: .vertical, spacing: 6)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    private(set) lazy var horizontalStack: PagePassThroughStackView = {
        let stack = PagePassThroughStackView(axis: .horizontal, spacing: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        return stack
    }()

    lazy var host = PageLayoutHost<HostPage> { [unowned self] area in
        switch area {
        case .top: .stack(topStack, alignment: .trailing)
        case .bottom: .stack(bottomStack)
        case .overlay: .pin(to: self, below: topStack)
        case .row: .stack(horizontalStack)
        case .frameBased: .mount(in: self)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        addSubview(topStack)
        addSubview(bottomStack)
        addSubview(horizontalStack)
        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            topStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            topStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),

            bottomStack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            bottomStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
            bottomStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -10),

            horizontalStack.centerYAnchor.constraint(equalTo: centerYAnchor),
            horizontalStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 10),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        host.viewDidLayoutSubviews()
    }
}

@Suite(.serialized)
@MainActor
struct PageLayoutHostTests {
    @Test func lifecycleDrivesLazyMountAppearLayoutAndUnmountAutomatically() throws {
        LifecycleLog.events = []
        let canvas = TestCanvas(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        let runtime = try PageRuntime(HostPage())

        // Applying before host attaches only binds data; UI stays lazy.
        try runtime.apply(.init(area: .top), session: "A")
        #expect(LifecycleLog.events == ["title.bind"])

        // Attaching (as in viewDidLoad) automatically creates and mounts the view.
        LifecycleLog.events = []
        canvas.host.attach(to: runtime)
        #expect(LifecycleLog.events == ["title.makeView", "title.willMount", "title.didMount"])

        // Appearance and layout callbacks forward to mounted components.
        LifecycleLog.events = []
        canvas.host.viewWillAppear(true)
        canvas.host.viewDidAppear(true)
        canvas.setNeedsLayout()
        canvas.layoutIfNeeded()
        #expect(LifecycleLog.events == ["title.willAppear", "title.didAppear", "title.didLayout"])

        // Removing from layout automatically runs disappear -> unmount -> unbind.
        LifecycleLog.events = []
        try runtime.apply(.init(visible: false), session: "A")
        #expect(LifecycleLog.events == [
            "title.willDisappear", "title.didDisappear",
            "title.willUnmount", "title.didUnmount",
            "title.unbind",
        ])

        // Re-adding while page is already appeared automatically catches up appear callbacks.
        LifecycleLog.events = []
        try runtime.apply(.init(area: .top, visible: true), session: "A")
        #expect(LifecycleLog.events == [
            "title.bind", "title.makeView",
            "title.willMount", "title.didMount",
            "title.willAppear", "title.didAppear",
        ])
    }

    @Test func stackAlignmentReorderAndFrameBasedMountWorkAutomatically() throws {
        let canvas = TestCanvas(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        let runtime = try PageRuntime(HostPage())
        var mounts = 0
        canvas.host.onMount(Title.self) { label in
            label.text = "Hello"
            mounts += 1
        }
        canvas.host.attach(to: runtime)

        func apply(_ state: HostState) throws {
            try runtime.apply(state, session: "A")
            canvas.setNeedsLayout()
            canvas.layoutIfNeeded()
        }

        try apply(.init(area: .top))
        let label = try #require(runtime.view(for: Title.self))
        let button = try #require(runtime.view(for: Action.self))
        #expect(label.convert(label.bounds, to: canvas) == CGRect(x: 230, y: 8, width: 80, height: 24))
        #expect(mounts == 1)

        try apply(.init(area: .top, reverse: true))
        #expect(button.convert(button.bounds, to: canvas).maxY <= label.convert(label.bounds, to: canvas).minY)
        #expect(mounts == 1)

        try apply(.init(area: .bottom, reverse: true))
        #expect(label.superview === canvas.bottomStack)
        #expect(mounts == 1)

        try apply(.init(area: .row, reverse: false))
        #expect(label.superview === canvas.horizontalStack)
        #expect(label.convert(label.bounds, to: canvas).maxX <= button.convert(button.bounds, to: canvas).minX)
        #expect(mounts == 1)

        // Frame-based mounting allows manual frame layout without Auto Layout constraints.
        try apply(.init(area: .frameBased))
        #expect(label.superview === canvas)
        label.frame = CGRect(x: 20, y: 40, width: 100, height: 30)
        #expect(label.frame == CGRect(x: 20, y: 40, width: 100, height: 30))

        try apply(.init(visible: false))
        #expect(label.superview == nil)
        #expect(button.superview == nil)
    }

    @Test func dynamicSlotRegistrationSupportsDeferredRNContainers() throws {
        LifecycleLog.events = []
        let runtime = try PageRuntime(HostPage())
        let host = PageLayoutHost<HostPage>()
        var mounts = 0
        host.onMount(Title.self) { _ in mounts += 1 }
        host.attach(to: runtime)
        host.viewWillAppear(false)
        host.viewDidAppear(false)

        try runtime.apply(.init(area: .overlay), session: "A")
        // Slot not yet registered by RN -> view is not even created yet.
        #expect(LifecycleLog.events == ["title.bind"])
        #expect(mounts == 0)

        // Simulate RN slot view mounting asynchronously.
        LifecycleLog.events = []
        let rnSlotA = UIView(frame: CGRect(x: 0, y: 0, width: 120, height: 40))
        host.register(.pin(to: rnSlotA), for: .overlay)
        rnSlotA.layoutIfNeeded()
        let label = try #require(runtime.view(for: Title.self))
        #expect(label.superview === rnSlotA)
        #expect(mounts == 1)
        #expect(LifecycleLog.events == [
            "title.makeView", "title.willMount", "title.didMount",
            "title.willAppear", "title.didAppear",
        ])

        // Replacing the RN slot container moves the view cleanly.
        let rnSlotB = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 50))
        host.register(.pin(to: rnSlotB), for: .overlay)
        rnSlotB.layoutIfNeeded()
        #expect(label.superview === rnSlotB)
        #expect(rnSlotA.subviews.isEmpty)
        #expect(mounts == 1)

        // Unregistering detaches the view without unbinding the runtime component.
        LifecycleLog.events = []
        host.unregister(.overlay)
        #expect(label.superview == nil)
        #expect(LifecycleLog.events == [
            "title.willDisappear", "title.didDisappear",
            "title.willUnmount", "title.didUnmount",
        ])
    }

    @Test func transferToAnotherHostRebindsOnceAndCleansOldConstraints() throws {
        let runtime = try PageRuntime(HostPage())
        try runtime.apply(.init(area: .overlay), session: "A")
        let preview = TestCanvas(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        let full = TestCanvas(frame: CGRect(x: 0, y: 0, width: 320, height: 500))
        var owner = ""
        preview.host.onMount(Action.self) { _ in owner = "preview" }
        full.host.onMount(Action.self) { _ in owner = "full" }

        preview.host.attach(to: runtime)
        let label = try #require(runtime.view(for: Title.self))
        let previewRules = preview.constraints.filter { $0.identifier == "PageComponentKit.slot" }
        #expect(!previewRules.isEmpty)
        #expect(owner == "preview")

        full.host.attach(to: runtime)
        #expect(owner == "full")
        #expect(label.isDescendant(of: full))
        #expect(previewRules.allSatisfy { !$0.isActive })

        preview.host.attach(to: runtime)
        #expect(owner == "preview")
        #expect(label.isDescendant(of: preview))
    }

    @Test func customSlotDelegatesMountAndUnmount() throws {
        let runtime = try PageRuntime(HostPage())
        var mountedViews: [UIView] = []
        var unmountedViews: [UIView] = []
        let host = PageLayoutHost<HostPage> { _ in
            .custom(
                id: "custom-slot",
                mount: { mountedViews.append($0) },
                unmount: { unmountedViews.append($0) }
            )
        }

        host.attach(to: runtime)
        try runtime.apply(.init(area: .overlay), session: "A")
        try runtime.apply(.init(area: .overlay), session: "A")
        #expect(mountedViews.count == 2)
        #expect(unmountedViews.isEmpty)

        try runtime.close()
        #expect(unmountedViews.count == 2)
    }
}
#endif
