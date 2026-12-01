import AppKit
import SwiftUI
import VsLikeKit

/// UML relation lines: hollow triangle for inheritance (dashed for interfaces), arrow for associations, diamond for
/// compositions, with labels and multiplicities.
struct RelationsLayer: View {
    let edges: [DiagramEdge]
    let zoom: Double
    let offset: CGSize

    var body: some View {
        Canvas { context, _ in
            for edge in edges {
                RelationsLayer.draw(RelationGlyph(edge, scale: zoom, offset: offset), in: &context)
            }
        }
    }

    static func draw(_ glyph: RelationGlyph, in context: inout GraphicsContext) {
        context.stroke(glyph.line, with: .color(RelationGlyph.ink), style: glyph.lineStyle)
        if let head = glyph.head {
            if glyph.isHollowHead {
                context.fill(head, with: .color(Color(nsColor: Palette.editorBackground)))
            }
            context.stroke(head, with: .color(RelationGlyph.ink), lineWidth: RelationGlyph.lineWidth)
        }
        if let diamond = glyph.diamond {
            context.fill(diamond, with: .color(RelationGlyph.ink))
        }
        if let label = glyph.label {
            context.draw(label.text, at: label.position, anchor: .center)
        }
    }
}

/// The paths and label of one relation line at a zoom level, shared by the canvas drawing (export) and the live shapes.
struct RelationGlyph {
    static let ink = Color.primary.opacity(0.62)
    static let lineWidth = 1.3

    let line: Path
    let lineStyle: StrokeStyle
    /// Triangle (hollow, filled with the background) for inheritance, open arrow otherwise; nil for the pieces of an
    /// inheritance tree without the head.
    let head: Path?
    let isHollowHead: Bool
    let diamond: Path?
    let label: (text: Text, position: CGPoint)?

    init(_ edge: DiagramEdge, scale: Double, offset: CGSize = .zero) {
        let points = edge.points.map { CGPoint(x: $0.x * scale + offset.width, y: $0.y * scale + offset.height) }
        let start = points[0], end = points[points.count - 1]
        let before = points[points.count - 2]
        let angle = atan2(end.y - before.y, end.x - before.x)
        let size = 12 * max(0.6, scale)
        func point(_ distance: Double, _ spread: Double) -> CGPoint {
            CGPoint(x: end.x - distance * cos(angle) + spread * sin(angle), y: end.y - distance * sin(angle) - spread * cos(angle))
        }
        let kind = edge.relation.kind
        isHollowHead = kind == .inheritance || kind == .implementation
        var line = Path()
        line.move(to: start)
        for point in points.dropFirst().dropLast() { line.addLine(to: point) }
        // The line stops at the base of a triangle, so it does not show through the hollow head.
        line.addLine(to: edge.hasHead && isHollowHead ? point(size, 0) : end)
        self.line = line
        lineStyle = StrokeStyle(lineWidth: Self.lineWidth, dash: kind == .implementation ? [6, 4] : [])
        if edge.hasHead {
            var head = Path()
            if isHollowHead {
                head.move(to: end)
                head.addLine(to: point(size, size * 0.55))
                head.addLine(to: point(size, -size * 0.55))
                head.closeSubpath()
            } else {
                head.move(to: point(size * 0.9, size * 0.45))
                head.addLine(to: end)
                head.addLine(to: point(size * 0.9, -size * 0.45))
            }
            self.head = head
        } else {
            head = nil
        }
        if edge.hasTail {
            let next = points[1]
            let back = atan2(start.y - next.y, start.x - next.x)
            func diamondPoint(_ distance: Double, _ spread: Double) -> CGPoint {
                CGPoint(x: start.x - distance * cos(back) + spread * sin(back), y: start.y - distance * sin(back) - spread * cos(back))
            }
            var diamond = Path()
            diamond.move(to: start)
            diamond.addLine(to: diamondPoint(size * 0.8, size * 0.45))
            diamond.addLine(to: diamondPoint(size * 1.6, 0))
            diamond.addLine(to: diamondPoint(size * 0.8, -size * 0.45))
            diamond.closeSubpath()
            self.diamond = diamond
        } else {
            diamond = nil
        }
        // Placed in diagram units by DiagramRouting, so the font scales exactly with the zoom to keep labels apart.
        label = edge.label.map { label in
            (Text(label.text).font(.system(size: DiagramLabel.fontSize * scale)).foregroundColor(.secondary),
             CGPoint(x: label.center.x * scale + offset.width, y: label.center.y * scale + offset.height))
        }
    }
}

/// The relation lines of the live canvas as vector shapes in content coordinates (zoomed, not panned). They move
/// with the boxes, so a pan step neither redraws nor rasterizes them again, unlike a canvas covering the view.
struct RelationShapes: View, Equatable {
    let edges: [DiagramEdge]
    let zoom: Double

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(edges.indices, id: \.self) { index in
                let glyph = RelationGlyph(edges[index], scale: zoom)
                glyph.line.stroke(RelationGlyph.ink, style: glyph.lineStyle)
                if let head = glyph.head {
                    if glyph.isHollowHead {
                        head.fill(Color(nsColor: Palette.editorBackground))
                    }
                    head.stroke(RelationGlyph.ink, lineWidth: RelationGlyph.lineWidth)
                }
                if let diamond = glyph.diamond {
                    diamond.fill(RelationGlyph.ink)
                }
                if let label = glyph.label {
                    label.text.fixedSize().position(label.position)
                }
            }
        }
    }
}
