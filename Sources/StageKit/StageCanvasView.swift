#if canImport(UIKit)
import UIKit

public extension ComponentRegistry where Content == UIView {
    @_disfavoredOverload
    func register<C: Component>(_ type: C.Type)
    where C.State == State, C.Content: UIView {
        registrations.append(.init(type, content: { $0 }))
    }
}

/// Optional fast-path measurement protocol for component views hosted inside `StageCanvas`.
/// Conform to this protocol when a view wants exact control over how it responds to a `ProposedSize`.
@MainActor
public protocol SizeFitting: AnyObject {
    func sizeThatFits(_ proposal: ProposedSize) -> CGSize
}

/// A flat UIKit canvas view that mounts `StageRuntime` components directly as subviews
/// and lays them out with `LayoutEngine` in O(N) time without `UIStackView` or global Auto Layout.
@MainActor
open class StageCanvas<Definition: Stage>: UIView where Definition.Content == UIView {
    private enum AppearanceState {
        case disappeared, appearing, appeared, disappearing
    }

    /// When `true`, `layoutMargins` are used as safe-area insets (useful when embedded inside a paging `UIScrollView`).
    public var usesLayoutMarginsAsSafeArea: Bool = false {
        didSet {
            if usesLayoutMarginsAsSafeArea != oldValue {
                setNeedsLayout()
            }
        }
    }

    private var mounted: [ComponentID: MountedViewEntry] = [:]
    private var mountedOrder: [ComponentID] = []
    private var mountActions: [ComponentID: (StageRuntime<Definition>) -> Void] = [:]
    private var externalContainers: [ComponentID: WeakViewBox] = [:]
    private weak var runtime: StageRuntime<Definition>?
    private var appearance: AppearanceState = .disappeared

    public override init(frame: CGRect) {
        super.init(frame: frame)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    isolated deinit {
        runtime?.detachHost(owner: self)
        for id in mountedOrder.reversed() {
            detachComponent(id, notifyLifecycle: false)
        }
    }

    /// Attaches this canvas to `runtime`. Subsequent `runtime.apply` and `runtime.close` calls
    /// automatically mount, reorder, lay out, and unmount component views.
    public func attach(to runtime: StageRuntime<Definition>) {
        if self.runtime !== runtime {
            self.runtime?.detachHost(owner: self)
            self.runtime = runtime
        }
        runtime.attachHost(
            owner: self,
            willRemove: { [weak self] ids in
                guard let self else { return }
                for id in ids {
                    self.detachComponent(id, notifyLifecycle: true)
                }
            },
            didUpdate: { [weak self] in
                self?.sync()
            }
        )
        sync()
    }

    /// Detaches this canvas from its runtime and unmounts all views owned by this canvas.
    public func detach() {
        for id in mountedOrder.reversed() {
            detachComponent(id, notifyLifecycle: true)
        }
        runtime?.detachHost(owner: self)
        runtime = nil
    }

    /// Registers a callback invoked whenever `component`'s view is mounted into this canvas
    /// (including when transferred back from another canvas).
    public func onMount<C: Component>(_ component: C.Type, perform: @escaping (C.Content) -> Void)
    where C.State == Definition.State {
        mountActions[component.id] = { runtime in
            if let view = runtime.view(for: component) { perform(view) }
        }
    }

    /// Mounts a component into an external container (such as a React Native placeholder view)
    /// instead of placing it directly on this canvas, while preserving lifecycle and reuse.
    public func registerExternalContainer(_ container: UIView, for id: ComponentID) {
        externalContainers[id] = WeakViewBox(container)
        sync()
    }

    /// Typed convenience overload for `registerExternalContainer(_:for:)`.
    public func registerExternalContainer<C: Component>(_ container: UIView, for component: C.Type)
    where C.State == Definition.State {
        registerExternalContainer(container, for: component.id)
    }

    /// Removes an external container mapping and returns the component to canvas layout if active.
    public func unregisterExternalContainer(for id: ComponentID) {
        guard externalContainers.removeValue(forKey: id) != nil else { return }
        sync()
    }

    /// Forwards `UIViewController.viewWillAppear(_:)` to all mounted components.
    public func viewWillAppear(_ animated: Bool) {
        appearance = .appearing
        guard let runtime else { return }
        for id in mountedOrder {
            runtime.notifyWillAppear(id, animated: animated)
        }
    }

    /// Forwards `UIViewController.viewDidAppear(_:)` to all mounted components.
    public func viewDidAppear(_ animated: Bool) {
        appearance = .appeared
        guard let runtime else { return }
        for id in mountedOrder {
            runtime.notifyDidAppear(id, animated: animated)
        }
    }

    /// Forwards `UIViewController.viewWillDisappear(_:)` to all mounted components.
    public func viewWillDisappear(_ animated: Bool) {
        appearance = .disappearing
        guard let runtime else { return }
        for id in mountedOrder.reversed() {
            runtime.notifyWillDisappear(id, animated: animated)
        }
    }

    /// Forwards `UIViewController.viewDidDisappear(_:)` to all mounted components.
    public func viewDidDisappear(_ animated: Bool) {
        appearance = .disappeared
        guard let runtime else { return }
        for id in mountedOrder.reversed() {
            runtime.notifyDidDisappear(id, animated: animated)
        }
    }

    /// Forwards infinite-feed visibility updates (`offScreen`, `onScreen`, `willCenter`, `centered`) to the attached runtime.
    public func setVisibility(_ visibility: Visibility) {
        runtime?.setVisibility(visibility)
    }

    open override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        if !usesLayoutMarginsAsSafeArea {
            setNeedsLayout()
        }
    }

    open override func layoutMarginsDidChange() {
        super.layoutMarginsDidChange()
        if usesLayoutMarginsAsSafeArea {
            setNeedsLayout()
        }
    }

    open override func layoutSubviews() {
        super.layoutSubviews()
        guard let runtime else { return }

        let insets = usesLayoutMarginsAsSafeArea ? layoutMargins : safeAreaInsets
        let scale = window?.screen.scale ?? traitCollection.displayScale
        let metrics = LayoutMetrics(
            safeAreaInsets: LayoutInsets(
                top: insets.top,
                leading: insets.left,
                bottom: insets.bottom,
                trailing: insets.right
            ),
            displayScale: scale > 0 ? scale : 1
        )

        let result = LayoutEngine.layout(
            runtime.layout,
            in: bounds,
            metrics: metrics
        ) { [weak self] id, proposal in
            guard let self, let entry = self.mounted[id], entry.externalContainer == nil, let view = entry.view else {
                return .zero
            }
            return Self.measureView(view, proposal: proposal)
        }

        for item in result.frames {
            guard let entry = mounted[item.id], entry.externalContainer == nil, let view = entry.view else { continue }
            if view.frame != item.frame {
                view.frame = item.frame
            }
        }

        for id in mountedOrder {
            runtime.notifyDidLayout(id)
        }
    }

    // MARK: - Synchronization

    private func sync() {
        guard let runtime else { return }
        let ids = runtime.componentIDs
        let activeSet = Set(ids)

        for id in mountedOrder.reversed() where !activeSet.contains(id) {
            detachComponent(id, notifyLifecycle: true)
        }

        var newlyMounted: [ComponentID] = []
        var canvasViewsInOrder: [UIView] = []

        for id in ids {
            guard let view = runtime.view(for: id) else {
                preconditionFailure("Missing view for active component '\(id.rawValue)'.")
            }

            let externalContainer = externalContainers[id]?.view
            let alreadyInHost = mounted[id]?.view === view && StageViewMountRegistry.shared.owner(of: view) === self

            if alreadyInHost, let existing = mounted[id], existing.externalContainer === externalContainer, existing.isIntact {
                if externalContainer == nil {
                    canvasViewsInOrder.append(view)
                }
                continue
            }

            if mounted[id] != nil {
                detachComponent(id, notifyLifecycle: false)
            }
            StageViewMountRegistry.shared.detach(view)

            if !alreadyInHost {
                runtime.notifyWillMount(id)
            }

            let entry = mount(view, in: externalContainer)
            mounted[id] = entry
            if !mountedOrder.contains(id) {
                mountedOrder.append(id)
            }
            StageViewMountRegistry.shared.register(view, owner: self) { [weak self] in
                self?.detachComponent(id, notifyLifecycle: false)
            }

            if externalContainer == nil {
                canvasViewsInOrder.append(view)
            }
            if !alreadyInHost {
                newlyMounted.append(id)
            }
        }

        mountedOrder = ids

        // Ensure canvas subview z-order strictly matches declaration order.
        for (targetIndex, view) in canvasViewsInOrder.enumerated() {
            if subviews.indices.contains(targetIndex), subviews[targetIndex] === view {
                continue
            }
            insertSubview(view, at: min(targetIndex, subviews.count))
        }

        for id in newlyMounted {
            runtime.notifyDidMount(id)
            mountActions[id]?(runtime)
            switch appearance {
            case .appearing:
                runtime.notifyWillAppear(id, animated: false)
            case .appeared:
                runtime.notifyWillAppear(id, animated: false)
                runtime.notifyDidAppear(id, animated: false)
            case .disappearing, .disappeared:
                break
            }
        }

        setNeedsLayout()
    }

    private func mount(_ view: UIView, in externalContainer: UIView?) -> MountedViewEntry {
        if let container = externalContainer {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
            let constraints = [
                view.topAnchor.constraint(equalTo: container.topAnchor),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            ]
            NSLayoutConstraint.activate(constraints)
            return MountedViewEntry(
                view: view,
                externalContainer: container,
                isIntact: { [weak view, weak container] in
                    guard let view, let container else { return false }
                    return view.superview === container
                },
                cleanup: { [weak view, weak container] in
                    NSLayoutConstraint.deactivate(constraints)
                    if let view, view.superview === container {
                        view.removeFromSuperview()
                    }
                }
            )
        } else {
            view.translatesAutoresizingMaskIntoConstraints = true
            addSubview(view)
            return MountedViewEntry(
                view: view,
                externalContainer: nil,
                isIntact: { [weak self, weak view] in
                    guard let self, let view else { return false }
                    return view.superview === self
                },
                cleanup: { [weak self, weak view] in
                    if let self, let view, view.superview === self {
                        view.removeFromSuperview()
                    }
                }
            )
        }
    }

    private func detachComponent(_ id: ComponentID, notifyLifecycle: Bool) {
        guard let entry = mounted.removeValue(forKey: id) else { return }
        mountedOrder.removeAll { $0 == id }

        if notifyLifecycle, let runtime {
            if appearance == .appearing || appearance == .appeared {
                runtime.notifyWillDisappear(id, animated: false)
                runtime.notifyDidDisappear(id, animated: false)
            }
            runtime.notifyWillUnmount(id)
        }

        if let view = entry.view {
            StageViewMountRegistry.shared.unregister(view, ifOwnedBy: self)
        }
        entry.cleanup()

        if notifyLifecycle {
            runtime?.notifyDidUnmount(id)
        }
    }

    // MARK: - Leaf View Measurement

    static func measureView(_ view: UIView, proposal: ProposedSize) -> CGSize {
        if let fitting = view as? any SizeFitting {
            return fitting.sizeThatFits(proposal)
        }

        if usesAutoLayoutInternally(view) {
            let compressed = view.systemLayoutSizeFitting(
                UIView.layoutFittingCompressedSize,
                withHorizontalFittingPriority: .fittingSizeLevel,
                verticalFittingPriority: .fittingSizeLevel
            )
            if let proposedW = proposal.width, compressed.width > proposedW {
                return view.systemLayoutSizeFitting(
                    CGSize(width: proposedW, height: UIView.layoutFittingCompressedSize.height),
                    withHorizontalFittingPriority: .required,
                    verticalFittingPriority: .fittingSizeLevel
                )
            }
            return compressed
        }

        let target = CGSize(
            width: proposal.width ?? CGFloat.greatestFiniteMagnitude,
            height: proposal.height ?? CGFloat.greatestFiniteMagnitude
        )
        let fitted = view.sizeThatFits(target)
        return CGSize(
            width: min(fitted.width, proposal.width ?? fitted.width),
            height: min(fitted.height, proposal.height ?? fitted.height)
        )
    }

    private static func usesAutoLayoutInternally(_ view: UIView) -> Bool {
        if !view.constraints.isEmpty { return true }
        for subview in view.subviews where !subview.translatesAutoresizingMaskIntoConstraints {
            return true
        }
        return false
    }
}

/// A `UIViewController` that hosts a `StageCanvas` as its root view and automatically
/// forwards all appearance lifecycle events to mounted components with zero boilerplate.
@MainActor
open class StageViewController<Definition: Stage>: UIViewController where Definition.Content == UIView {
    public let canvas = StageCanvas<Definition>()

    public init(runtime: StageRuntime<Definition>? = nil) {
        super.init(nibName: nil, bundle: nil)
        if let runtime {
            canvas.attach(to: runtime)
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    open override func loadView() {
        view = canvas
    }

    /// Attaches the underlying canvas to `runtime`.
    public func attach(to runtime: StageRuntime<Definition>) {
        canvas.attach(to: runtime)
    }

    /// Registers a mount callback on the underlying canvas.
    public func onMount<C: Component>(_ component: C.Type, perform: @escaping (C.Content) -> Void)
    where C.State == Definition.State {
        canvas.onMount(component, perform: perform)
    }

    open override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        canvas.viewWillAppear(animated)
    }

    open override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        canvas.viewDidAppear(animated)
    }

    open override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        canvas.viewWillDisappear(animated)
    }

    open override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        canvas.viewDidDisappear(animated)
    }
}

// MARK: - Internal Mount Bookkeeping

@MainActor
private final class WeakViewBox {
    weak var view: UIView?
    init(_ view: UIView) { self.view = view }
}

@MainActor
private struct MountedViewEntry {
    weak var view: UIView?
    weak var externalContainer: UIView?
    private let intactCheck: () -> Bool
    let cleanup: () -> Void

    init(
        view: UIView,
        externalContainer: UIView?,
        isIntact: @escaping () -> Bool,
        cleanup: @escaping () -> Void
    ) {
        self.view = view
        self.externalContainer = externalContainer
        self.intactCheck = isIntact
        self.cleanup = cleanup
    }

    var isIntact: Bool { intactCheck() }
}

@MainActor
private final class StageViewMountRegistry {
    final class Token {
        weak var owner: AnyObject?
        let detach: () -> Void

        init(owner: AnyObject, detach: @escaping () -> Void) {
            self.owner = owner
            self.detach = detach
        }
    }

    static let shared = StageViewMountRegistry()
    private let table = NSMapTable<UIView, Token>.weakToStrongObjects()

    func owner(of view: UIView) -> AnyObject? {
        table.object(forKey: view)?.owner
    }

    func register(_ view: UIView, owner: AnyObject, detach: @escaping () -> Void) {
        table.setObject(Token(owner: owner, detach: detach), forKey: view)
    }

    func unregister(_ view: UIView, ifOwnedBy owner: AnyObject) {
        if table.object(forKey: view)?.owner === owner {
            table.removeObject(forKey: view)
        }
    }

    func detach(_ view: UIView) {
        guard let token = table.object(forKey: view) else { return }
        table.removeObject(forKey: view)
        token.detach()
    }
}
#endif
