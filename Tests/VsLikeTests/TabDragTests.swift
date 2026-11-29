import CoreGraphics
import Foundation
import Testing
@testable import VsLike

@Suite("Dragging a tab: where it lands")
struct TabDragTests {
    let a = UUID(), b = UUID(), c = UUID()
    let tabBar = CGRect(x: 0, y: 0, width: 600, height: 36)
    let editor = CGRect(x: 0, y: 36, width: 600, height: 400)

    var frames: [UUID: CGRect] {
        [a: CGRect(x: 8, y: 5, width: 100, height: 26),
         b: CGRect(x: 110, y: 5, width: 100, height: 26),
         c: CGRect(x: 212, y: 5, width: 100, height: 26)]
    }

    private func target(_ point: CGPoint, dragging id: UUID, canSplit: Bool = true) -> TabDropTarget? {
        TabDropResolver.target(at: point, dragging: id, tabFrames: frames, tabBar: tabBar, editor: editor, canSplit: canSplit)
    }

    @Test func tabBar_leftOfATabsMiddleInsertsBeforeIt() {
        #expect(target(CGPoint(x: 120, y: 18), dragging: c) == .reorder(before: b))
        #expect(target(CGPoint(x: 20, y: 18), dragging: c) == .reorder(before: a))
    }

    @Test func tabBar_rightOfTheLastTabMovesToTheEnd() {
        #expect(target(CGPoint(x: 500, y: 18), dragging: a) == .reorder(before: nil))
    }

    @Test func tabBar_ignoresTheDraggedTabItself() {
        // Over the left half of the dragged tab b: the next other tab is c.
        #expect(target(CGPoint(x: 130, y: 18), dragging: b) == .reorder(before: c))
    }

    @Test func editor_leftAndRightHalves() {
        #expect(target(CGPoint(x: 100, y: 200), dragging: a) == .pane(.leading))
        #expect(target(CGPoint(x: 450, y: 200), dragging: a) == .pane(.trailing))
    }

    @Test func editor_noSplitTargetWithASingleTab() {
        #expect(target(CGPoint(x: 100, y: 200), dragging: a, canSplit: false) == nil)
    }

    @Test func outsideTabBarAndEditor_noTarget() {
        #expect(target(CGPoint(x: 100, y: 600), dragging: a) == nil)
    }
}

@Suite("Split editor: pane widths")
struct SplitLayoutTests {
    @Test func half_splitsTheSpaceEvenly() {
        #expect(SplitLayout.leadingWidth(total: 1001, fraction: 0.5) == 500)
    }

    @Test func clampsSoBothPanesKeepTheirMinimum() {
        #expect(SplitLayout.leadingWidth(total: 1001, fraction: 0.01) == SplitLayout.minimumPaneWidth)
        #expect(SplitLayout.leadingWidth(total: 1001, fraction: 0.99) == 1000 - SplitLayout.minimumPaneWidth)
    }

    @Test func tooNarrowForTwoMinimums_fallsBackToHalf() {
        #expect(SplitLayout.leadingWidth(total: 301, fraction: 0.9) == 150)
    }
}
