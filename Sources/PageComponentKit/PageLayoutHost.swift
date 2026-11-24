#if canImport(UIKit)
import UIKit

public extension PageComponentRegistry where Content == UIView {
    @_disfavoredOverload
    func register<Component: PageComponent>(_ type: Component.Type)
    where Component.State == State, Component.Content: UIView {
        registrations.append(.init(type, content: { $0 }))
    }
}

/// A UIView that ignores touches on its own empty background while forwarding touches to subviews.
@MainActor
open class PagePassThroughView: UIView {
    override open func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// A UIStackView that ignores touches on its own empty background while forwarding touches to arranged subviews.
@MainActor
open class PagePassThroughStackView: UIStackView {
    public convenience init(
        axis: NSLayoutConstraint.Axis,
        spacing: CGFloat = 0,
        alignment: UIStackView.Alignment = .fill,
        distribution: UIStackView.Distribution = .fill
    ) {
        self.init(frame: .zero)
        self.axis = axis
        self.spacing = spacing
        self.alignment = alignment
        self.distribution = distribution
    }

    override open func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

/// Describes where and how a component's view should be mounted inside a UIKit view hierarchy.
@MainActor
public struct PageSlot {
    public enum Alignment: Hashable, Sendable {
        case fill, leading, center, trailing
    }

    enum Storage {
        case pin(UIView, UIEdgeInsets, UIView?)
        case mount(UIView, UIView?, ((UIView) -> [NSLayoutConstraint])?)
        case stack(UIStackView, Int, Alignment)
        case custom(AnyHashable, (UIView) -> Void, (UIView) -> Void)
    }

    enum TargetKey: Equatable {
        case pin(ObjectIdentifier, UIEdgeInsets, ObjectIdentifier?)
        case mount(ObjectIdentifier, ObjectIdentifier?, Bool)
        case stack(ObjectIdentifier, Alignment)
        case custom(AnyHashable)
    }

    let storage: Storage

    var targetKey: TargetKey {
        switch storage {
        case let .pin(view, insets, sibling):
            .pin(ObjectIdentifier(view), insets, sibling.map(ObjectIdentifier.init))
        case let .mount(parent, sibling, constraints):
            .mount(ObjectIdentifier(parent), sibling.map(ObjectIdentifier.init), constraints != nil)
        case let .stack(stack, _, alignment):
            .stack(ObjectIdentifier(stack), alignment)
        case let .custom(id, _, _):
            .custom(id)
        }
    }

    /// Pins a component's view to all four edges of `container` (ideal for full-bleed views or RN slot containers).
    public static func pin(
        to container: UIView,
        insets: UIEdgeInsets = .zero,
        below sibling: UIView? = nil
    ) -> PageSlot {
        PageSlot(storage: .pin(container, insets, sibling))
    }

    /// Adds a component's view directly into `parent` just like `addSubview` in `viewDidLoad`.
    /// Supply `constraints` for Auto Layout, or omit it to position the view via `frame` in `layoutSubviews`.
    public static func mount(
        in parent: UIView,
        below sibling: UIView? = nil,
        constraints: ((UIView) -> [NSLayoutConstraint])? = nil
    ) -> PageSlot {
        PageSlot(storage: .mount(parent, sibling, constraints))
    }

    /// Mounts component views into a vertical or horizontal UIStackView.
    /// Regions sharing the same stack view are ordered by `order`, then declaration order.
    public static func stack(
        _ stackView: UIStackView,
        order: Int = 0,
        alignment: Alignment = .fill
    ) -> PageSlot {
        PageSlot(storage: .stack(stackView, order, alignment))
    }

    /// Delegates mounting and unmounting directly to caller-supplied closures.
    public static func custom(
        id: AnyHashable = UUID(),
        mount: @escaping (UIView) -> Void,
        unmount: @escaping (UIView) -> Void
    ) -> PageSlot {
        PageSlot(storage: .custom(id, mount, unmount))
    }
}

/// Bridges a `PageRuntime` with UIKit view hierarchy and UIViewController lifecycle events.
@MainActor
public final class PageLayoutHost<Definition: PageDefinition> where Definition.Content == UIView {
    private enum AppearanceState {
        case disappeared, appearing, appeared, disappearing
    }

    private let slotProvider: ((Definition.Region) -> PageSlot?)?
    private var registeredSlots: [Definition.Region: PageSlot] = [:]
    private var mounted: [PageComponentID: MountedEntry<Definition.Region>] = [:]
    private var mountedOrder: [PageComponentID] = []
    private var mountActions: [PageComponentID: (PageRuntime<Definition>) -> Void] = [:]
    private weak var runtime: PageRuntime<Definition>?
    private var appearance: AppearanceState = .disappeared

    /// Creates a host whose slots are registered dynamically via `register(_:for:)`.
    public convenience init() {
        self.init(slotProvider: nil)
    }

    /// Creates a host that resolves regions via a closure.
    /// Returning `nil` defers mounting until a slot is provided or registered.
    public init(slot: @escaping (Definition.Region) -> PageSlot?) {
        self.slotProvider = slot
    }

    private init(slotProvider: ((Definition.Region) -> PageSlot?)?) {
        self.slotProvider = slotProvider
    }

    isolated deinit {
        runtime?.detachHost(owner: self)
        for id in mountedOrder.reversed() {
            detachComponent(id, notifyLifecycle: false)
        }
    }

    /// Attaches this host to `runtime` (typically called once in `viewDidLoad`).
    /// Mounted views will stay synchronized automatically whenever `runtime.apply` or `runtime.close` runs.
    public func attach(to runtime: PageRuntime<Definition>) {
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

    /// Detaches this host from its current runtime and unmounts all views owned by this host.
    public func detach() {
        for id in mountedOrder.reversed() {
            detachComponent(id, notifyLifecycle: true)
        }
        runtime?.detachHost(owner: self)
        runtime = nil
    }

    /// Dynamically registers a slot for `region`, overriding any static closure mapping.
    /// Ideal for React Native or dynamic container views that mount asynchronously.
    public func register(_ slot: PageSlot, for region: Definition.Region) {
        registeredSlots[region] = slot
        sync()
    }

    /// Removes a dynamically registered slot for `region` and detaches any component currently mounted in it.
    public func unregister(_ region: Definition.Region) {
        guard registeredSlots.removeValue(forKey: region) != nil else { return }
        sync()
    }

    /// Registers a callback invoked when a component's view is mounted into this host
    /// (including when transferred back from another host).
    public func onMount<C: PageComponent>(_ component: C.Type, perform: @escaping (C.Content) -> Void)
    where C.State == Definition.State {
        mountActions[component.id] = { runtime in
            if let view = runtime.view(for: component) { perform(view) }
        }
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

    /// Forwards `UIViewController.viewDidLayoutSubviews()` / `UIView.layoutSubviews()` to all mounted components.
    public func viewDidLayoutSubviews() {
        guard let runtime else { return }
        for id in mountedOrder {
            runtime.notifyDidLayout(id)
        }
    }

    private func sync() {
        guard let runtime else { return }
        let placements = runtime.placements

        var resolved: [(placement: PagePlacement<Definition.Region>, view: UIView, slot: PageSlot)] = []
        var activeIDs: Set<PageComponentID> = []
        for placement in placements {
            guard let slot = resolveSlot(for: placement.region) else { continue }
            guard let view = runtime.view(for: placement) else {
                preconditionFailure("Missing mounted view for \(placement.component.rawValue)")
            }
            resolved.append((placement, view, slot))
            activeIDs.insert(placement.component)
        }

        for id in mountedOrder.reversed() where !activeIDs.contains(id) {
            detachComponent(id, notifyLifecycle: true)
        }

        var stackGroups: [ObjectIdentifier: (stack: UIStackView, items: [(order: Int, arrangedView: UIView)])] = [:]
        var stackOrder: [ObjectIdentifier] = []
        var newlyMounted: [PageComponentID] = []

        for item in resolved {
            let id = item.placement.component
            let region = item.placement.region
            let view = item.view
            let slot = item.slot
            let alreadyInHost = mounted[id]?.view === view && PageViewMountRegistry.shared.owner(of: view) === self

            if alreadyInHost,
               let existing = mounted[id],
               existing.region == region,
               existing.targetKey == slot.targetKey,
               existing.isIntact {
                if case let .stack(stack, order, _) = slot.storage {
                    let stackID = ObjectIdentifier(stack)
                    if stackGroups[stackID] == nil { stackOrder.append(stackID) }
                    stackGroups[stackID, default: (stack, [])].items.append((order, existing.arrangedView))
                }
                continue
            }

            if mounted[id] != nil {
                // Moving between slots within the same host: clean up old slot without triggering unmount lifecycle.
                detachComponent(id, notifyLifecycle: false)
            }
            PageViewMountRegistry.shared.detach(view)

            if !alreadyInHost {
                runtime.notifyWillMount(id)
            }

            let entry = mount(view, region: region, into: slot)
            mounted[id] = entry
            if !mountedOrder.contains(id) {
                mountedOrder.append(id)
            }
            PageViewMountRegistry.shared.register(view, owner: self) { [weak self] in
                self?.detachComponent(id, notifyLifecycle: false)
            }

            if case let .stack(stack, order, _) = slot.storage {
                let stackID = ObjectIdentifier(stack)
                if stackGroups[stackID] == nil { stackOrder.append(stackID) }
                stackGroups[stackID, default: (stack, [])].items.append((order, entry.arrangedView))
            }

            if !alreadyInHost {
                newlyMounted.append(id)
            }
        }

        // Preserve placement order in mountedOrder.
        mountedOrder = resolved.map(\.placement.component)

        // Swift's stable sort preserves declaration order for equal `order` values.
        for stackID in stackOrder {
            guard let group = stackGroups[stackID] else { continue }
            let stack = group.stack
            let sorted = group.items.sorted { $0.order < $1.order }
            for (index, item) in sorted.enumerated() {
                let arranged = item.arrangedView
                if stack.arrangedSubviews.indices.contains(index), stack.arrangedSubviews[index] === arranged {
                    continue
                }
                if arranged.superview === stack {
                    stack.removeArrangedSubview(arranged)
                } else {
                    arranged.removeFromSuperview()
                }
                let targetIndex = min(index, stack.arrangedSubviews.count)
                stack.insertArrangedSubview(arranged, at: targetIndex)
                stack.setNeedsLayout()
            }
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
    }

    private func resolveSlot(for region: Definition.Region) -> PageSlot? {
        registeredSlots[region] ?? slotProvider?(region)
    }

    private func addSubview(_ view: UIView, to parent: UIView, below sibling: UIView?) {
        if let sibling, sibling.superview === parent {
            parent.insertSubview(view, belowSubview: sibling)
        } else {
            parent.addSubview(view)
        }
    }

    private func mount(_ view: UIView, region: Definition.Region, into slot: PageSlot) -> MountedEntry<Definition.Region> {
        switch slot.storage {
        case let .pin(container, insets, sibling):
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view, to: container, below: sibling)
            let constraints = [
                view.topAnchor.constraint(equalTo: container.topAnchor, constant: insets.top),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -insets.bottom),
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: insets.left),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -insets.right),
            ]
            for rule in constraints { rule.identifier = "PageComponentKit.slot" }
            NSLayoutConstraint.activate(constraints)
            return MountedEntry(
                view: view,
                region: region,
                targetKey: slot.targetKey,
                arrangedView: view,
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

        case let .mount(parent, sibling, makeConstraints):
            addSubview(view, to: parent, below: sibling)
            var constraints: [NSLayoutConstraint] = []
            if let makeConstraints {
                view.translatesAutoresizingMaskIntoConstraints = false
                constraints = makeConstraints(view)
                for rule in constraints { rule.identifier = "PageComponentKit.slot" }
                NSLayoutConstraint.activate(constraints)
            }
            return MountedEntry(
                view: view,
                region: region,
                targetKey: slot.targetKey,
                arrangedView: view,
                isIntact: { [weak view, weak parent] in
                    guard let view, let parent else { return false }
                    return view.superview === parent
                },
                cleanup: { [weak view, weak parent] in
                    if !constraints.isEmpty {
                        NSLayoutConstraint.deactivate(constraints)
                    }
                    if let view, view.superview === parent {
                        view.removeFromSuperview()
                    }
                }
            )

        case let .stack(stack, _, alignment):
            if alignment == .fill {
                view.translatesAutoresizingMaskIntoConstraints = false
                return MountedEntry(
                    view: view,
                    region: region,
                    targetKey: slot.targetKey,
                    arrangedView: view,
                    isIntact: { [weak view, weak stack] in
                        guard let view, let stack else { return false }
                        return view.superview === stack
                    },
                    cleanup: { [weak view, weak stack] in
                        if let view, let stack, view.superview === stack {
                            stack.removeArrangedSubview(view)
                            view.removeFromSuperview()
                        }
                    }
                )
            } else {
                let wrapper = PagePassThroughView()
                wrapper.translatesAutoresizingMaskIntoConstraints = false
                view.translatesAutoresizingMaskIntoConstraints = false
                wrapper.addSubview(view)
                let constraints = stackWrapperConstraints(for: view, in: wrapper, axis: stack.axis, alignment: alignment)
                NSLayoutConstraint.activate(constraints)
                return MountedEntry(
                    view: view,
                    region: region,
                    targetKey: slot.targetKey,
                    arrangedView: wrapper,
                    isIntact: { [weak view, weak wrapper, weak stack] in
                        guard let view, let wrapper, let stack else { return false }
                        return view.superview === wrapper && wrapper.superview === stack
                    },
                    cleanup: { [weak view, weak wrapper, weak stack] in
                        NSLayoutConstraint.deactivate(constraints)
                        if let view, view.superview === wrapper {
                            view.removeFromSuperview()
                        }
                        if let wrapper, let stack, wrapper.superview === stack {
                            stack.removeArrangedSubview(wrapper)
                            wrapper.removeFromSuperview()
                        } else {
                            wrapper?.removeFromSuperview()
                        }
                    }
                )
            }

        case let .custom(_, mountAction, unmountAction):
            mountAction(view)
            return MountedEntry(
                view: view,
                region: region,
                targetKey: slot.targetKey,
                arrangedView: view,
                isIntact: { true },
                cleanup: { [weak view] in
                    if let view { unmountAction(view) }
                }
            )
        }
    }

    private func detachComponent(_ id: PageComponentID, notifyLifecycle: Bool) {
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
            PageViewMountRegistry.shared.unregister(view, ifOwnedBy: self)
        }
        entry.cleanup()

        if notifyLifecycle {
            runtime?.notifyDidUnmount(id)
        }
    }

    private func stackWrapperConstraints(
        for view: UIView,
        in wrapper: UIView,
        axis: NSLayoutConstraint.Axis,
        alignment: PageSlot.Alignment
    ) -> [NSLayoutConstraint] {
        var rules: [NSLayoutConstraint] = []
        switch axis {
        case .vertical:
            rules += [
                view.topAnchor.constraint(equalTo: wrapper.topAnchor),
                view.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
            ]
            switch alignment {
            case .fill:
                rules += [
                    view.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
                    view.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
                ]
            case .leading:
                rules += [
                    view.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
                    view.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor),
                ]
            case .trailing:
                rules += [
                    view.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
                    view.leadingAnchor.constraint(greaterThanOrEqualTo: wrapper.leadingAnchor),
                ]
            case .center:
                rules += [
                    view.centerXAnchor.constraint(equalTo: wrapper.centerXAnchor),
                    view.leadingAnchor.constraint(greaterThanOrEqualTo: wrapper.leadingAnchor),
                    view.trailingAnchor.constraint(lessThanOrEqualTo: wrapper.trailingAnchor),
                ]
            }
        case .horizontal:
            rules += [
                view.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            ]
            switch alignment {
            case .fill:
                rules += [
                    view.topAnchor.constraint(equalTo: wrapper.topAnchor),
                    view.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
                ]
            case .leading:
                rules += [
                    view.topAnchor.constraint(equalTo: wrapper.topAnchor),
                    view.bottomAnchor.constraint(lessThanOrEqualTo: wrapper.bottomAnchor),
                ]
            case .trailing:
                rules += [
                    view.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
                    view.topAnchor.constraint(greaterThanOrEqualTo: wrapper.topAnchor),
                ]
            case .center:
                rules += [
                    view.centerYAnchor.constraint(equalTo: wrapper.centerYAnchor),
                    view.topAnchor.constraint(greaterThanOrEqualTo: wrapper.topAnchor),
                    view.bottomAnchor.constraint(lessThanOrEqualTo: wrapper.bottomAnchor),
                ]
            }
        @unknown default:
            rules += [
                view.topAnchor.constraint(equalTo: wrapper.topAnchor),
                view.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor),
                view.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
                view.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            ]
        }
        for rule in rules { rule.identifier = "PageComponentKit.slot" }
        return rules
    }
}

@MainActor
private struct MountedEntry<Region: Hashable> {
    weak var view: UIView?
    let region: Region
    let targetKey: PageSlot.TargetKey
    let arrangedView: UIView
    private let intactCheck: () -> Bool
    let cleanup: () -> Void

    init(
        view: UIView,
        region: Region,
        targetKey: PageSlot.TargetKey,
        arrangedView: UIView,
        isIntact: @escaping () -> Bool,
        cleanup: @escaping () -> Void
    ) {
        self.view = view
        self.region = region
        self.targetKey = targetKey
        self.arrangedView = arrangedView
        self.intactCheck = isIntact
        self.cleanup = cleanup
    }

    var isIntact: Bool { intactCheck() }
}

@MainActor
private final class PageViewMountRegistry {
    final class Token {
        weak var owner: AnyObject?
        let detach: () -> Void

        init(owner: AnyObject, detach: @escaping () -> Void) {
            self.owner = owner
            self.detach = detach
        }
    }

    static let shared = PageViewMountRegistry()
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
