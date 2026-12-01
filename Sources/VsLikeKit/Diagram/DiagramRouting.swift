import CoreGraphics
import Foundation

/// One drawn line of the diagram: a polyline from the source towards the target.
public struct DiagramEdge: Sendable, Equatable {
    /// The relation the line belongs to; its kind decides the style. A shared inheritance line carries the relation of
    /// one of the derived types.
    public let relation: DiagramRelation
    public let points: [CGPoint]
    /// Arrowhead (triangle or open arrow) at the last point. The pieces of an inheritance tree have one head, at the
    /// line into the base type.
    public let hasHead: Bool
    /// Filled diamond of a composition at the first point.
    public let hasTail: Bool
    public let label: DiagramLabel?

    public init(relation: DiagramRelation, points: [CGPoint], hasHead: Bool = true, hasTail: Bool = false, label: DiagramLabel? = nil) {
        self.relation = relation
        self.points = points
        self.hasHead = hasHead
        self.hasTail = hasTail
        self.label = label
    }

    public var start: CGPoint { points[0] }
    public var end: CGPoint { points[points.count - 1] }
}

/// Role name(s) of an association, centered on `center`.
public struct DiagramLabel: Sendable, Equatable {
    public static let fontSize = 10.0
    static let charWidth = 6.0
    static let height = 13.0

    public let text: String
    public let center: CGPoint

    var frame: CGRect {
        let width = Double(text.count) * Self.charWidth
        return CGRect(x: center.x - width / 2, y: center.y - Self.height / 2, width: width, height: Self.height)
    }
}

/// Lines between boxes:
/// - Two or more types deriving from (or implementing) the same type below it share one tree: each drops into a
///   horizontal line above them, from which one line with one triangle leads to the base type. Derived types right of
///   their base share the same tree turned sideways.
/// - Associations of the same kind between the same two types are one line with all role names.
/// - Every other relation is a straight line between the borders of its boxes.
/// Labels go to the first spot along their line that covers no box and no other label.
public enum DiagramRouting {
    /// Distance of the shared horizontal line above the derived types.
    static let busOffset = 24.0
    /// Minimum space between a base type and its derived types for a tree.
    static let treeMinimumGap = 20.0
    /// Horizontal distance of the inheritance and implementation trunks of a type that has both.
    static let trunkSpacing = 10.0

    public static func edges(relations: [DiagramRelation], frames: [String: CGRect]) -> [DiagramEdge] {
        let shown = relations.filter { $0.from != $0.to && frames[$0.from] != nil && frames[$0.to] != nil }
        var (edges, routed) = trees(shown.filter(\.isHierarchy), frames: frames)
        var straight: [(relation: DiagramRelation, labels: [String])] = []
        for relation in shown where !routed.contains(relation) {
            let text = relation.label.map { relation.isMany ? $0 + " [*]" : $0 }
            if let index = straight.firstIndex(where: { $0.relation.from == relation.from && $0.relation.to == relation.to && $0.relation.kind == relation.kind }) {
                if let text, !straight[index].labels.contains(text) { straight[index].labels.append(text) }
            } else {
                straight.append((relation, text.map { [$0] } ?? []))
            }
        }
        var taken: [CGRect] = []
        for (relation, labels) in straight {
            let from = frames[relation.from]!, to = frames[relation.to]!
            let start = DiagramGeometry.border(of: from, towards: CGPoint(x: to.midX, y: to.midY))
            let end = DiagramGeometry.border(of: to, towards: CGPoint(x: from.midX, y: from.midY))
            var label: DiagramLabel?
            if !labels.isEmpty {
                label = place(labels.joined(separator: ", "), from: start, to: end, avoiding: Array(frames.values) + taken)
                taken.append(label!.frame)
            }
            edges.append(DiagramEdge(relation: relation, points: [start, end], hasTail: relation.kind == .composition, label: label))
        }
        return edges
    }

    /// The lines of the hierarchy trees and the relations they draw.
    private static func trees(_ relations: [DiagramRelation], frames: [String: CGRect]) -> ([DiagramEdge], Set<DiagramRelation>) {
        var groups: [(base: String, kind: RelationKind, relations: [DiagramRelation])] = []
        for relation in relations {
            if let index = groups.firstIndex(where: { $0.base == relation.to && $0.kind == relation.kind }) {
                groups[index].relations.append(relation)
            } else {
                groups.append((relation.to, relation.kind, [relation]))
            }
        }
        var edges: [DiagramEdge] = []
        var routed: Set<DiagramRelation> = []
        for group in groups {
            let hasBoth = groups.contains { $0.base == group.base && $0.kind != group.kind }
            let trunkShift = hasBoth ? (group.kind == .inheritance ? -trunkSpacing : trunkSpacing) : 0
            // A tree below the base (vertical arrangement) or, turned sideways, right of it (horizontal one): the
            // direction in which all derived types stand, else the one with the most of them. The sideways tree is the
            // vertical one with x and y swapped.
            let candidates = [false, true].map { transposed in
                let flip = { (rect: CGRect) in transposed ? CGRect(x: rect.minY, y: rect.minX, width: rect.height, height: rect.width) : rect }
                let base = flip(frames[group.base]!)
                var seen: Set<String> = []
                let derived = group.relations.filter { flip(frames[$0.from]!).minY >= base.maxY + treeMinimumGap && seen.insert($0.from).inserted }
                return (transposed: transposed, base: base, derived: derived, children: derived.map { flip(frames[$0.from]!) })
            }
            let all = Set(group.relations.map(\.from)).count
            guard let chosen = candidates.first(where: { $0.derived.count == all }) ?? candidates.max(by: { $0.derived.count < $1.derived.count }),
                  chosen.derived.count >= 2 else { continue }
            let tree = self.tree(base: chosen.base, children: chosen.children, relations: chosen.derived, trunkX: chosen.base.midX + trunkShift)
            edges += chosen.transposed ? tree.map { DiagramEdge(relation: $0.relation, points: $0.points.map { CGPoint(x: $0.y, y: $0.x) }, hasHead: $0.hasHead) } : tree
            routed.formUnion(chosen.derived)
        }
        return (edges, routed)
    }

    /// One tree below `base`: a vertical drop from the top of each child into a horizontal line above them, and one
    /// vertical line with the head from there into the bottom of the base.
    private static func tree(base: CGRect, children: [CGRect], relations: [DiagramRelation], trunkX: Double) -> [DiagramEdge] {
        let top = children.map(\.minY).min()!
        let busY = top - min(busOffset, (top - base.maxY) / 2)
        var edges = zip(relations, children).map { relation, child in
            DiagramEdge(relation: relation, points: [CGPoint(x: child.midX, y: child.minY), CGPoint(x: child.midX, y: busY)], hasHead: false)
        }
        let xs = children.map(\.midX) + [CGFloat(trunkX)]
        if xs.max()! - xs.min()! > 0.5 {
            edges.append(DiagramEdge(relation: relations[0], points: [CGPoint(x: xs.min()!, y: busY), CGPoint(x: xs.max()!, y: busY)], hasHead: false))
        }
        edges.append(DiagramEdge(relation: relations[0], points: [CGPoint(x: trunkX, y: busY), CGPoint(x: trunkX, y: base.maxY)]))
        return edges
    }

    /// The label at the first of several spots along the line (near the target first, where lines of the same source
    /// have spread apart, then further away from the line) that overlaps none of `obstacles`; the spot near the target
    /// if every spot is taken.
    private static func place(_ text: String, from start: CGPoint, to end: CGPoint, avoiding obstacles: [CGRect]) -> DiagramLabel {
        let length = max(1, hypot(end.x - start.x, end.y - start.y))
        // Unit normal pointing up (or right for vertical lines), so the label sits beside the line, not on it.
        var normal = CGPoint(x: (end.y - start.y) / length, y: -(end.x - start.x) / length)
        if normal.y > 0 || (abs(normal.y) < 0.001 && normal.x < 0) { normal = CGPoint(x: -normal.x, y: -normal.y) }
        let width = Double(text.count) * DiagramLabel.charWidth
        let offset = abs(normal.x) * width / 2 + abs(normal.y) * DiagramLabel.height / 2 + 3
        // Beside the line first; where boxes leave no room (a short line between close boxes), further away from it.
        let near = [0.8, 0.65, 0.5, 0.35, 0.2].flatMap { t in [offset, -offset].map { (t, $0) } }
        let away = (2...12).flatMap { step in [0.5, 0.75, 0.25].flatMap { t in [offset, -offset].map { (t, $0 * Double(step)) } } }
        let candidates = (near + away).map { t, side in
            DiagramLabel(text: text, center: CGPoint(x: start.x + (end.x - start.x) * t + normal.x * side, y: start.y + (end.y - start.y) * t + normal.y * side))
        }
        return candidates.first { label in !obstacles.contains { $0.intersects(label.frame) } } ?? candidates[0]
    }
}

extension DiagramRelation {
    var isHierarchy: Bool { kind == .inheritance || kind == .implementation }
}
