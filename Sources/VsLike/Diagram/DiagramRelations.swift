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
                let start = CGPoint(x: edge.start.x * zoom + offset.width, y: edge.start.y * zoom + offset.height)
                let end = CGPoint(x: edge.end.x * zoom + offset.width, y: edge.end.y * zoom + offset.height)
                RelationsLayer.draw(edge.relation, from: start, to: end, scale: zoom, in: &context)
            }
        }
    }

    static func draw(_ relation: DiagramRelation, from start: CGPoint, to end: CGPoint, scale: Double, in context: inout GraphicsContext) {
        let glyph = RelationGlyph(relation, from: start, to: end, scale: scale)
        context.stroke(glyph.line, with: .color(RelationGlyph.ink), style: glyph.lineStyle)
        if glyph.isHollowHead {
            context.fill(glyph.head, with: .color(Color(nsColor: Palette.editorBackground)))
        }
        context.stroke(glyph.head, with: .color(RelationGlyph.ink), lineWidth: RelationGlyph.lineWidth)
        if let diamond = glyph.diamond {
            context.fill(diamond, with: .color(RelationGlyph.ink))
        }
        if let label = glyph.label {
            context.draw(label.text, at: label.position, anchor: .center)
        }
    }
}

/// The paths and label of one relation line, shared by the canvas drawing (export) and the live shapes.
struct RelationGlyph {
    static let ink = Color.primary.opacity(0.62)
    static let lineWidth = 1.3

    let line: Path
    let lineStyle: StrokeStyle
    /// Triangle (hollow, filled with the background) for inheritance, open arrow otherwise.
    let head: Path
    let isHollowHead: Bool
    let diamond: Path?
    let label: (text: Text, position: CGPoint)?

    init(_ relation: DiagramRelation, from start: CGPoint, to end: CGPoint, scale: Double) {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let size = 12 * max(0.6, scale)
        func point(_ distance: Double, _ spread: Double) -> CGPoint {
            CGPoint(x: end.x - distance * cos(angle) + spread * sin(angle), y: end.y - distance * sin(angle) - spread * cos(angle))
        }
        let isHierarchy = relation.kind == .inheritance || relation.kind == .implementation
        var line = Path()
        line.move(to: start)
        line.addLine(to: isHierarchy ? point(size, 0) : end)
        self.line = line
        lineStyle = StrokeStyle(lineWidth: Self.lineWidth, dash: relation.kind == .implementation ? [6, 4] : [])
        isHollowHead = isHierarchy
        var head = Path()
        if isHierarchy {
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
        if relation.kind == .composition {
            let back = atan2(start.y - end.y, start.x - end.x)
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
        if !isHierarchy, let label = relation.label {
            let text = Text(relation.isMany ? "\(label) [*]" : label).font(.system(size: 10 * max(0.7, scale))).foregroundColor(.secondary)
            self.label = (text, CGPoint(x: (start.x + end.x) / 2, y: (start.y + end.y) / 2 - 8))
        } else {
            label = nil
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
                let edge = edges[index]
                let glyph = RelationGlyph(edge.relation, from: CGPoint(x: edge.start.x * zoom, y: edge.start.y * zoom),
                                          to: CGPoint(x: edge.end.x * zoom, y: edge.end.y * zoom), scale: zoom)
                glyph.line.stroke(RelationGlyph.ink, style: glyph.lineStyle)
                if glyph.isHollowHead {
                    glyph.head.fill(Color(nsColor: Palette.editorBackground))
                }
                glyph.head.stroke(RelationGlyph.ink, lineWidth: RelationGlyph.lineWidth)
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
