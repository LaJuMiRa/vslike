import SwiftUI

/// Widths of the two editor panes. Replaces `HSplitView`, which gives a pane added later an arbitrary width.
enum SplitLayout {
    static let minimumPaneWidth: CGFloat = 220
    static let dividerWidth: CGFloat = 1

    /// Width of the left pane for the given share of the space; both panes keep their minimum when possible.
    static func leadingWidth(total: CGFloat, fraction: CGFloat) -> CGFloat {
        let available = max(0, total - dividerWidth)
        guard available >= 2 * minimumPaneWidth else { return (available / 2).rounded(.down) }
        return min(max((available * fraction).rounded(.down), minimumPaneWidth), available - minimumPaneWidth)
    }
}

/// The line between the panes. Dragging it changes the share of the left pane, a double click resets it to half.
struct SplitDivider: View {
    @Binding var fraction: CGFloat
    let totalWidth: CGFloat

    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(width: SplitLayout.dividerWidth)
            .overlay {
                // A wider, invisible grip than the 1-point line.
                Color.clear
                    .frame(width: 9)
                    .contentShape(Rectangle())
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named(SplitDivider.coordinateSpace))
                            .onChanged { value in
                                guard totalWidth > 0 else { return }
                                fraction = min(max(value.location.x / totalWidth, 0), 1)
                            }
                    )
                    .onTapGesture(count: 2) { fraction = 0.5 }
            }
    }

    nonisolated static let coordinateSpace = "splitEditor"
}
