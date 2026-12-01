import CoreGraphics
import Foundation

/// Turns the ordered rows of one group into box origins. Lines are checked with the same routing the canvas draws
/// (`DiagramRouting`): the gap below a row is the smallest at which no line between the two rows comes closer than
/// `lineClearance` to a box it does not connect, and a box that a longer line still runs through is pushed sideways.
struct Positioner {
    let graph: LayerGraph
    let sizes: [String: CGSize]
    let relations: [DiagramRelation]

    func place(_ rows: [[String]]) -> [String: CGPoint] {
        var left: [String: Double] = [:]
        for row in rows {
            var x = 0.0
            for node in row {
                left[node] = x
                x += width(node) + AutoLayout.horizontalGap
            }
        }
        // Down: center under the types above; up: center over the types below; down again for the final alignment.
        for index in rows.indices.dropFirst() { align(rows[index], to: graph.above, left: &left) }
        for index in rows.indices.reversed().dropFirst() { align(rows[index], to: graph.below, left: &left) }
        for index in rows.indices.dropFirst() { align(rows[index], to: graph.above, left: &left) }

        var tops: [Double] = []
        var y = 0.0
        for (index, row) in rows.enumerated() {
            tops.append(y)
            let next = index + 1 < rows.count ? rows[index + 1] : []
            y += height(of: row) + gap(between: row, and: next, left: left)
        }
        clearLines(rows, tops: tops, left: &left)

        var origins: [String: CGPoint] = [:]
        for (row, rowTop) in zip(rows, tops) {
            for node in row { origins[node] = CGPoint(x: left[node] ?? 0, y: rowTop) }
        }
        return origins
    }

    private func width(_ node: String) -> Double { sizes[node].map { Double($0.width) } ?? BoxMetrics.minWidth }

    private func height(_ node: String) -> Double { sizes[node].map { Double($0.height) } ?? 0 }

    private func height(of row: [String]) -> Double { row.map(height).max() ?? 0 }

    /// Moves each type of a row towards the average center of its related types, keeping order and gaps. The row is
    /// then shifted so that the deviations balance out.
    private func align(_ row: [String], to related: [String: [String]], left: inout [String: Double]) {
        let current = left
        let wanted = row.map { node -> Double? in
            let centers = (related[node] ?? []).compactMap { other in current[other].map { $0 + width(other) / 2 } }
            return centers.isEmpty ? nil : centers.reduce(0, +) / Double(centers.count) - width(node) / 2
        }
        var placed: [Double] = []
        var cursor = -Double.greatestFiniteMagnitude
        for (node, want) in zip(row, wanted) {
            let x = max(want ?? current[node] ?? 0, cursor)
            placed.append(x)
            cursor = x + width(node) + AutoLayout.horizontalGap
        }
        let deviations = zip(placed, wanted).compactMap { x, want in want.map { x - $0 } }
        let shift = deviations.isEmpty ? 0 : deviations.reduce(0, +) / Double(deviations.count)
        for (node, x) in zip(row, placed) {
            left[node] = x - shift
        }
    }

    /// The smallest gap below a row (in grid steps) at which no line between the two rows runs through a box of
    /// either row other than its ends.
    private func gap(between row: [String], and next: [String], left: [String: Double]) -> Double {
        let nodes = row + next
        let members = Set(nodes)
        let between = relations.filter { members.contains($0.from) && members.contains($0.to) }
        guard !between.isEmpty else { return AutoLayout.verticalGap }
        let lower = Set(next)
        let rowHeight = height(of: row)
        var gap = AutoLayout.verticalGap
        while gap < AutoLayout.maxVerticalGap {
            let frames = Dictionary(uniqueKeysWithValues: nodes.map { node in
                (node, CGRect(x: left[node] ?? 0, y: lower.contains(node) ? rowHeight + gap : 0, width: width(node), height: height(node)))
            })
            if Self.collision(DiagramRouting.edges(relations: between, frames: frames), frames: frames, skipping: []) == nil {
                return gap
            }
            gap += BoxMetrics.gridSize
        }
        return AutoLayout.maxVerticalGap
    }

    /// Pushes every box that a line runs through sideways until the line passes it at `lineClearance`. The rest of
    /// the row on that side moves along, so the order and the gaps stay and boxes never overlap. A push never moves a
    /// box the line ends at; a box between two such boxes in its own row cannot be cleared and stays.
    private func clearLines(_ rows: [[String]], tops: [Double], left: inout [String: Double]) {
        let rowOf = Dictionary(rows.enumerated().flatMap { index, row in row.map { ($0, index) } }, uniquingKeysWith: { first, _ in first })
        var stuck: Set<[String]> = []
        for _ in 0..<(AutoLayout.clearingPushesPerType * rowOf.count) {
            let frames = Dictionary(uniqueKeysWithValues: rowOf.map { node, row in
                (node, CGRect(x: left[node] ?? 0, y: tops[row], width: width(node), height: height(node)))
            })
            guard let found = Self.collision(DiagramRouting.edges(relations: relations, frames: frames), frames: frames, skipping: stuck) else { return }
            let row = rows[rowOf[found.blocker]!]
            let index = row.firstIndex(of: found.blocker)!
            let box = frames[found.blocker]!
            let right = Array(row[index...]), leftSide = Array(row[...index])
            let movesEnd = { (part: [String]) in !found.ends.isDisjoint(with: part) }
            var toRight = box.midX >= (found.span.lowerBound + found.span.upperBound) / 2
            if toRight && movesEnd(right) || !toRight && movesEnd(leftSide) { toRight.toggle() }
            if toRight && movesEnd(right) || !toRight && movesEnd(leftSide) {
                stuck.insert(found.key)
                continue
            }
            let shift = toRight
                ? found.span.upperBound + AutoLayout.lineClearance - box.minX
                : found.span.lowerBound - AutoLayout.lineClearance - box.maxX
            for node in toRight ? right : leftSide { left[node, default: 0] += shift }
        }
    }

    struct Collision {
        let blocker: String
        /// The boxes the colliding line segment starts or ends at.
        let ends: Set<String>
        /// Horizontal extent of the segment at the height of the blocker.
        let span: ClosedRange<Double>
        /// Identifies the collision for the set of collisions that cannot be cleared.
        let key: [String]
    }

    /// The first line segment that comes closer than `lineClearance` to a box it does not start or end at.
    static func collision(_ edges: [DiagramEdge], frames: [String: CGRect], skipping stuck: Set<[String]>) -> Collision? {
        let names = frames.keys.sorted()
        for edge in edges {
            for (index, (a, b)) in zip(edge.points, edge.points.dropFirst()).enumerated() {
                let ends = Set(names.filter { name in
                    let touching = frames[name]!.insetBy(dx: -1, dy: -1)
                    return touching.contains(a) || touching.contains(b)
                })
                for name in names where !ends.contains(name) {
                    let key = [name, edge.relation.from, edge.relation.to, String(index)]
                    if !stuck.contains(key), let span = span(from: a, to: b, near: frames[name]!) {
                        return Collision(blocker: name, ends: ends, span: span, key: key)
                    }
                }
            }
        }
        return nil
    }

    /// Overlap below which a segment counts as clear of a box, so rounding after a push does not count as a collision.
    private static let tolerance = 0.5

    /// Horizontal extent of the segment at the height of the box, if it comes closer to the box than `lineClearance`.
    private static func span(from start: CGPoint, to end: CGPoint, near box: CGRect) -> ClosedRange<Double>? {
        let area = box.insetBy(dx: -AutoLayout.lineClearance, dy: -AutoLayout.lineClearance)
        let span: ClosedRange<Double>
        if abs(end.y - start.y) < 0.001 {
            guard start.y >= area.minY, start.y <= area.maxY else { return nil }
            span = min(start.x, end.x)...max(start.x, end.x)
        } else {
            let a = (area.minY - start.y) / (end.y - start.y), b = (area.maxY - start.y) / (end.y - start.y)
            let low = max(0, min(a, b)), high = min(1, max(a, b))
            guard low <= high else { return nil }
            let x0 = start.x + (end.x - start.x) * low, x1 = start.x + (end.x - start.x) * high
            span = min(x0, x1)...max(x0, x1)
        }
        guard span.upperBound > area.minX + tolerance, span.lowerBound < area.maxX - tolerance else { return nil }
        return span
    }
}
