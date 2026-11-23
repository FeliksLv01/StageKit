#if canImport(UIKit)
import PageComponentKit
import Testing
import UIKit

private enum Area: Hashable { case top, bottom }
private struct HostState {
    var area: Area = .top
    var width = 80.0
    var reverse = false
    var visible = true
}

@PageComponent
@MainActor
private final class Title {
    typealias State = HostState
    func makeView() -> UILabel { UILabel() }
}

@PageComponent
@MainActor
private final class Action {
    typealias State = HostState
    func makeView() -> UIButton { UIButton() }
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
            Title.place(in: state.area).styled(.init(alignment: .trailing, width: state.width, height: 24, spacingAfter: 5))
            if !state.reverse { Action.place(in: state.area) }
        }
    }
}

@PageManifest(Title.self)
@MainActor
private struct DirectPage {
    typealias Content = UIView
    typealias State = HostState
    @PageLayoutBuilder<PageColumn>
    static func layout(for state: HostState) -> [PagePlacement<PageColumn>] {
        Title.place(in: PageColumn(.center, offsetY: state.reverse ? 20 : 0))
            .styled(.init(alignment: .leading, height: 24, widthFraction: 0.84))
    }
}

@MainActor
struct PageLayoutHostTests {
    private func host() -> PageLayoutHost<HostPage> {
        let host = PageLayoutHost<HostPage> { area in
            switch area {
            case .top: .init(.init(.top, inset: 10, offsetY: 8))
            case .bottom: .init(.init(.bottom, inset: 10, offsetY: -8))
            }
        }
        host.frame = CGRect(x: 0, y: 0, width: 320, height: 500)
        return host
    }

    @Test func movesResizeAndReorderWithoutDuplicatingConstraintsOrEvents() throws {
        let host = host()
        let runtime = try PageRuntime(HostPage())
        var mounts = 0
        host.onMount(Title.self) { label in
            label.text = "Hello"
            mounts += 1
        }
        func render(_ state: HostState) throws {
            try runtime.apply(state, session: "A")
            host.render(runtime)
            host.layoutIfNeeded()
        }
        try render(.init())
        let label: UILabel = try #require(runtime.view(for: Title.self))
        let button: UIButton = try #require(runtime.view(for: Action.self))
        let widthRule = try #require(label.constraints.first { $0.identifier == "PageComponentKit.placement" && $0.firstAttribute == .width })
        #expect(label.convert(label.bounds, to: host) == CGRect(x: 230, y: 8, width: 80, height: 24))
        try render(.init())
        #expect(widthRule.isActive)
        try render(.init(area: .bottom, width: 120, reverse: true))
        #expect(!widthRule.isActive)
        #expect(label.constraints.filter { $0.identifier == "PageComponentKit.placement" && $0.firstAttribute == .width && $0.isActive }.count == 1)
        let frame = label.convert(label.bounds, to: host)
        #expect(frame == CGRect(x: 190, y: 468, width: 120, height: 24))
        #expect(button.convert(button.bounds, to: host).maxY <= frame.minY)
        #expect(mounts == 1)
        try render(.init(visible: false))
        #expect(label.superview == nil && label.constraints.allSatisfy { $0.identifier != "PageComponentKit.placement" || !$0.isActive })
    }

    @Test func relativeWidthSurvivesColumnChangesAndReleasesOnRemoval() throws {
        let runtime = try PageRuntime(DirectPage())
        let host = PageLayoutHost<DirectPage>()
        host.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
        try runtime.apply(.init(), session: "A")
        host.render(runtime)
        let label = try #require(runtime.view(for: Title.self))
        let row = try #require(label.superview)
        func widthRules() -> [NSLayoutConstraint] {
            row.constraints.filter { $0.firstItem === label && $0.secondItem === row && $0.firstAttribute == .width }
        }
        let initialRule = try #require(widthRules().first)
        for reverse in [true, false, true] {
            try runtime.apply(.init(reverse: reverse), session: "A")
            host.render(runtime)
            host.layoutIfNeeded()
            #expect(widthRules().count == 1 && initialRule.isActive)
            #expect(abs(label.bounds.width - 252) < 0.01)
            #expect(label.convert(label.bounds, to: host).midY == (reverse ? 220 : 200))
        }
        try runtime.close()
        host.render(runtime)
        #expect(!initialRule.isActive && label.superview == nil)
    }

    @Test func transferToAnotherHostRebindsOnceAndDeactivatesOldRules() throws {
        let runtime = try PageRuntime(HostPage())
        try runtime.apply(.init(), session: "A")
        let preview = host()
        let full = host()
        var owner = ""
        preview.onMount(Action.self) { _ in owner = "preview" }
        full.onMount(Action.self) { _ in owner = "full" }
        preview.render(runtime)
        let label = try #require(runtime.view(for: Title.self))
        let original = try #require(label.constraints.first { $0.identifier == "PageComponentKit.placement" && $0.firstAttribute == .width })
        #expect(owner == "preview")
        full.render(runtime)
        #expect(owner == "full" && !original.isActive && label.isDescendant(of: full))
        preview.render(runtime)
        #expect(owner == "preview" && label.isDescendant(of: preview))
        #expect(label.constraints.filter { $0.identifier == "PageComponentKit.placement" && $0.firstAttribute == .width && $0.isActive }.count == 1)
    }

    @Test func invalidStyleLeavesCurrentViewsMounted() throws {
        let runtime = try PageRuntime(HostPage())
        try runtime.apply(.init(), session: "A")
        let label = try #require(runtime.view(for: Title.self))
        #expect(throws: PageConfigurationError.invalidStyle(Title.id)) {
            try runtime.apply(.init(width: -1), session: "B")
        }
        #expect(runtime.view(for: Title.self) === label && runtime.session == "A")
    }
}
#endif
