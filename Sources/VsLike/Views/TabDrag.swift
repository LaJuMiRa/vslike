import SwiftUI

/// Where a dragged tab lands: at a position in the tab bar, or as the left or right editor pane.
enum TabDropTarget: Equatable {
    /// In front of the given tab; nil is behind the last tab.
    case reorder(before: UUID?)
    case pane(Workspace.SplitEdge)
}

enum TabDropResolver {
    /// The target under `point`. All rectangles share the coordinate space of the drag.
    static func target(at point: CGPoint, dragging id: UUID, tabFrames: [UUID: CGRect], tabBar: CGRect, editor: CGRect, canSplit: Bool) -> TabDropTarget? {
        if tabBar.contains(point) {
            let others = tabFrames.filter { $0.key != id }.sorted { $0.value.minX < $1.value.minX }
            return .reorder(before: others.first { point.x < $0.value.midX }?.key)
        }
        if canSplit, editor.contains(point) {
            return .pane(point.x < editor.midX ? .leading : .trailing)
        }
        return nil
    }
}

/// Tracks a tab dragged with the mouse inside the window. It does not use the system drag and drop, so the
/// editor's text view cannot swallow the drop and no modifier key is needed.
@MainActor
@Observable
final class TabDragController {
    nonisolated static let coordinateSpace = "tabDrag"

    var tabFrames: [UUID: CGRect] = [:]
    var tabBarFrame: CGRect = .zero
    var editorFrame: CGRect = .zero
    private(set) var draggedID: UUID?
    private(set) var location: CGPoint = .zero
    private(set) var target: TabDropTarget?

    func update(_ id: UUID, at point: CGPoint, canSplit: Bool) {
        draggedID = id
        location = point
        target = TabDropResolver.target(at: point, dragging: id, tabFrames: tabFrames, tabBar: tabBarFrame, editor: editorFrame, canSplit: canSplit)
    }

    func finish(in workspace: Workspace) {
        defer {
            draggedID = nil
            target = nil
        }
        guard let id = draggedID, let target, let tab = workspace.tab(withID: id) else { return }
        switch target {
        case let .reorder(before): workspace.moveTab(id, before: before)
        case let .pane(edge): workspace.place(tab, at: edge)
        }
    }
}

/// Left and right halves over the editor while a tab is dragged; the one under the mouse is highlighted.
struct TabDropZones: View {
    let target: TabDropTarget?

    var body: some View {
        HStack(spacing: 0) {
            zone(.leading, title: "Open on the Left", symbol: "rectangle.lefthalf.inset.filled")
            zone(.trailing, title: "Open on the Right", symbol: "rectangle.righthalf.inset.filled")
        }
        .allowsHitTesting(false)
    }

    private func zone(_ edge: Workspace.SplitEdge, title: LocalizedStringKey, symbol: String) -> some View {
        let isTargeted = target == .pane(edge)
        return Rectangle()
            .fill(isTargeted ? Color.vsAccent.opacity(0.22) : Color.primary.opacity(0.04))
            .overlay {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.vsAccent.opacity(isTargeted ? 0.9 : 0.35), style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(8)
            }
            .overlay {
                Label(title, systemImage: symbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(isTargeted ? Color.vsAccent : .secondary)
            }
    }
}

/// The tab that follows the mouse while it is dragged.
struct TabDragPreview: View {
    let tab: EditorTab

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: tab.symbol).font(.system(size: 11, weight: .medium)).foregroundStyle(Color.vsAccent)
            Text(tab.title).font(.system(size: 12, weight: .medium)).lineLimit(1)
        }
        .padding(.horizontal, 10)
        .frame(height: 26)
        .background(.background, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        .allowsHitTesting(false)
    }
}
