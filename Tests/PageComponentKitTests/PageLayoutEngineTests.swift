import CoreGraphics
import Foundation
import PageComponentKit
import Testing

struct PageLayoutEngineTests {
    @Test func verticalStackWithSpacerAndSafeAreaComputesExactFrames() {
        let layout = PageZStack {
            PageLayoutNode.component("stage").fill()

            PageVStack(spacing: 8) {
                PageLayoutNode.component("header")
                PageSpacer(minLength: 8)
                PageLayoutNode.component("chat")
                PageLayoutNode.component("toolbar")
            }
            .padding(top: 6, leading: 14, bottom: 8, trailing: 14)
            .safeArea()
        }

        let metrics = PageLayoutMetrics(
            safeAreaInsets: PageEdgeInsets(top: 44, leading: 0, bottom: 34, trailing: 0),
            displayScale: 2
        )

        let sizes: [PageComponentID: CGSize] = [
            "stage": .zero,
            "header": CGSize(width: 200, height: 40),
            "chat": CGSize(width: 200, height: 120),
            "toolbar": CGSize(width: 200, height: 48),
        ]

        let result = PageLayoutEngine.layout(
            layout,
            in: CGRect(x: 0, y: 0, width: 390, height: 844),
            metrics: metrics
        ) { id, _ in
            sizes[id] ?? .zero
        }

        // Declaration order = back-to-front z-order.
        #expect(result.frames.map(\.id) == ["stage", "header", "chat", "toolbar"])

        // Stage fills full canvas, ignoring safe area.
        #expect(result.frame(for: "stage") == CGRect(x: 0, y: 0, width: 390, height: 844))

        // Header starts at safeArea.top (44) + padding.top (6) = 50, stretched width = 390 - 28 = 362.
        #expect(result.frame(for: "header") == CGRect(x: 14, y: 50, width: 362, height: 40))

        // Toolbar ends at 844 - safeArea.bottom (34) - padding.bottom (8) = 802 -> y = 802 - 48 = 754.
        #expect(result.frame(for: "toolbar") == CGRect(x: 14, y: 754, width: 362, height: 48))

        // Chat sits 8pt above toolbar -> y = 754 - 8 - 120 = 626.
        #expect(result.frame(for: "chat") == CGRect(x: 14, y: 626, width: 362, height: 120))
    }

    @Test func horizontalStackAlignmentsAndSpacerWork() {
        let layout = PageHStack(alignment: .center, spacing: 10) {
            PageLayoutNode.component("left")
            PageSpacer()
            PageLayoutNode.component("right")
        }

        let sizes: [PageComponentID: CGSize] = [
            "left": CGSize(width: 60, height: 20),
            "right": CGSize(width: 80, height: 40),
        ]

        let result = PageLayoutEngine.layout(
            layout,
            in: CGRect(x: 0, y: 0, width: 300, height: 60)
        ) { id, _ in
            sizes[id] ?? .zero
        }

        #expect(result.frame(for: "left") == CGRect(x: 0, y: 20, width: 60, height: 20))
        #expect(result.frame(for: "right") == CGRect(x: 220, y: 10, width: 80, height: 40))
    }

    @Test func relativeWidthMaxWidthAspectRatioAndOffsetResolveAccurately() {
        let layout = PageZStack {
            PageLayoutNode.component("gift")
                .frame(relativeWidth: 0.88, maxWidth: 354, aspectRatio: 1)

            PageLayoutNode.component("event")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                .offset(x: -14, y: -24)
        }

        let result = PageLayoutEngine.layout(
            layout,
            in: CGRect(x: 0, y: 0, width: 420, height: 800)
        ) { id, _ in
            id == "event" ? CGSize(width: 64, height: 66) : .zero
        }

        // 420 * 0.88 = 369.6 -> clamped to 354, aspectRatio 1 -> 354 x 354, centered.
        #expect(result.frame(for: "gift") == CGRect(x: 33, y: 223, width: 354, height: 354))

        // Trailing aligned: x = 420 - 64 = 356, offset -14 => 342; y = (800 - 66)/2 = 367, offset -24 => 343.
        #expect(result.frame(for: "event") == CGRect(x: 342, y: 343, width: 64, height: 66))
    }

    @Test func conditionalBranchesOmitEmptyNodesWithoutAddingSpacing() {
        @PageLayoutBuilder
        func build(showMiddle: Bool) -> PageLayoutNode {
            PageVStack(alignment: .leading, spacing: 12) {
                PageLayoutNode.component("first")
                if showMiddle {
                    PageLayoutNode.component("middle")
                }
                PageLayoutNode.component("last")
            }
        }

        let collapsed = PageLayoutEngine.layout(
            build(showMiddle: false),
            in: CGRect(x: 0, y: 0, width: 200, height: 200)
        ) { _, _ in CGSize(width: 100, height: 30) }

        #expect(collapsed.frames.map(\.id) == ["first", "last"])
        #expect(collapsed.frame(for: "first") == CGRect(x: 0, y: 0, width: 100, height: 30))
        #expect(collapsed.frame(for: "last") == CGRect(x: 0, y: 42, width: 100, height: 30))
    }

    @Test func layoutTreeRoundTripsThroughJSONIncludingInfinity() throws {
        let original = PageZStack {
            PageLayoutNode.component("stage").fill()
            PageVStack(spacing: 8) {
                PageLayoutNode.component("header")
                PageSpacer(minLength: 10)
                PageLayoutNode.component("widget")
                    .frame(width: 152, height: 46)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(horizontal: 14, vertical: 8)
            .safeArea([.top, .bottom])
        }

        let data = try JSONEncoder().encode(original)
        let decoded = try JSONDecoder().decode(PageLayoutNode.self, from: data)
        #expect(decoded == original)
    }

    @Test func solverMeasuresEachLeafExactlyOnce() {
        let layout = PageZStack {
            PageVStack(spacing: 8) {
                PageHStack(spacing: 6) {
                    PageLayoutNode.component("a")
                    PageLayoutNode.component("b")
                }
                PageSpacer()
                PageLayoutNode.component("c")
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(12)
            .safeArea()
        }

        var counts: [PageComponentID: Int] = [:]
        _ = PageLayoutEngine.layout(layout, in: CGRect(x: 0, y: 0, width: 320, height: 640)) { id, _ in
            counts[id, default: 0] += 1
            return CGSize(width: 50, height: 30)
        }

        #expect(counts == ["a": 1, "b": 1, "c": 1])
    }
}
