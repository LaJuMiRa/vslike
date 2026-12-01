import CoreGraphics
import Foundation

/// Layered layout for class diagrams:
/// 1. Layers: base types and interfaces above the types that derive from them, used types (fields, properties) below
///    the type that uses them. Uses that would contradict the inheritance or form a cycle are left out.
/// 2. Order within a layer: each type moves towards the average position of its neighbours (several sweeps down and
///    up), which removes most line crossings.
/// 3. Positions: derived types are centered under their base and the other way round, without overlaps.
/// 4. Clearing: a box that a relation line runs through is pushed sideways out of its way, with the rest of its row.
/// Types without any relation are arranged in a block below. Existing positions stay; only unplaced types are arranged
/// (or all of them with `all`).
public enum AutoLayout {
    static let horizontalGap = 60.0
    static let verticalGap = 80.0
    /// Upper limit of the gap below a row whose lines run far sideways (see `Positioner.gap`); lines that would need
    /// more are cleared by pushing boxes aside.
    static let maxVerticalGap = 400.0
    static let sweeps = 4
    static let isolatedRowWidth = 1200.0
    /// Distance a relation line keeps from boxes it does not connect (more than the grid snapping moves a box).
    static let lineClearance = 20.0
    /// Upper limit of boxes pushed aside per type, in case pushes keep creating new collisions.
    static let clearingPushesPerType = 20

    public static func arrange(_ document: DiagramDocument, model: DiagramModel, all: Bool) -> DiagramDocument {
        let shown = Set(document.types.map(\.fullName))
        let types = model.types.filter { shown.contains($0.fullName) }
        let toPlace = all ? types : types.filter { document.find($0.fullName)?.isPlaced != true }
        guard !toPlace.isEmpty else {
            return document
        }
        let placing = Set(toPlace.map(\.fullName))
        let placed = all ? [] : document.types.filter { $0.isPlaced && !placing.contains($0.fullName) }
        let top = placed.isEmpty
            ? BoxMetrics.gridSize
            : placed.map { p in p.y + BoxMetrics.size(model.find(p.fullName) ?? DiagramType(fullName: p.fullName, name: p.fullName, kind: .class), collapsed: p.collapsed).height }.max()! + verticalGap

        let sorted = toPlace.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        let sizes = Dictionary(uniqueKeysWithValues: sorted.map { ($0.fullName, BoxMetrics.size($0, collapsed: document.find($0.fullName)?.collapsed ?? false)) })
        let graph = LayerGraph(nodes: sorted.map(\.fullName), relations: model.relations)
        let rows = graph.orderedRows()
        let positions = Positioner(graph: graph, sizes: sizes).place(rows, top: top)

        var result = document
        for (name, origin) in positions {
            let collapsed = document.find(name)?.collapsed ?? false
            result = result.with(TypePlacement(fullName: name, x: BoxMetrics.snap(origin.x), y: BoxMetrics.snap(origin.y), collapsed: collapsed))
        }
        return result
    }
}

/// The relations between the types to arrange as a layered graph.
private struct LayerGraph {
    let nodes: [String]
    /// Edges from the upper to the lower type; acyclic.
    let below: [String: [String]]
    let above: [String: [String]]
    /// Derived types and implementations below each type (the part of `below` that comes from inheritance).
    let subtypes: [String: [String]]
    /// Every relation in both directions, also the ones left out of the layering.
    let neighbors: [String: Set<String>]

    init(nodes: [String], relations: [DiagramRelation]) {
        self.nodes = nodes
        let members = Set(nodes)
        let inner = relations.filter { $0.from != $0.to && members.contains($0.from) && members.contains($0.to) }
        let hierarchy = inner.filter { $0.kind == .inheritance || $0.kind == .implementation }.map { (upper: $0.to, lower: $0.from) }
        let uses = inner.filter { $0.kind == .association || $0.kind == .composition }.map { (upper: $0.from, lower: $0.to) }

        var below: [String: [String]] = [:]
        func reaches(_ start: String, _ target: String) -> Bool {
            var stack = [start]
            var seen: Set<String> = []
            while let node = stack.popLast() {
                if node == target { return true }
                if seen.insert(node).inserted { stack.append(contentsOf: below[node] ?? []) }
            }
            return false
        }
        // Inheritance first, so a use never turns a derived type above its base.
        for edge in hierarchy + uses where !(below[edge.upper] ?? []).contains(edge.lower) && !reaches(edge.lower, edge.upper) {
            below[edge.upper, default: []].append(edge.lower)
        }
        self.below = below
        var subtypes: [String: [String]] = [:]
        for edge in hierarchy where !(subtypes[edge.upper] ?? []).contains(edge.lower) {
            subtypes[edge.upper, default: []].append(edge.lower)
        }
        self.subtypes = subtypes
        var above: [String: [String]] = [:]
        for (upper, lowers) in below {
            for lower in lowers { above[lower, default: []].append(upper) }
        }
        self.above = above
        var neighbors: [String: Set<String>] = [:]
        for relation in inner {
            neighbors[relation.from, default: []].insert(relation.to)
            neighbors[relation.to, default: []].insert(relation.from)
        }
        self.neighbors = neighbors
    }

    var isolated: [String] { nodes.filter { neighbors[$0] == nil } }

    /// Longest-path layers of the connected types, each ordered to reduce crossings.
    func orderedRows() -> [[String]] {
        let connected = nodes.filter { neighbors[$0] != nil }
        var indegree = Dictionary(uniqueKeysWithValues: connected.map { ($0, above[$0]?.count ?? 0) })
        var layer: [String: Int] = [:]
        var queue = connected.filter { indegree[$0] == 0 }
        while !queue.isEmpty {
            let node = queue.removeFirst()
            for lower in below[node] ?? [] {
                layer[lower] = max(layer[lower] ?? 0, (layer[node] ?? 0) + 1)
                indegree[lower, default: 0] -= 1
                if indegree[lower] == 0 { queue.append(lower) }
            }
        }
        let depth = connected.map { layer[$0] ?? 0 }.max() ?? -1
        var rows = (0...max(depth, 0)).map { level in connected.filter { (layer[$0] ?? 0) == level } }
        if depth < 0 { rows = [] }
        for _ in 0..<AutoLayout.sweeps {
            for index in rows.indices.dropFirst() {
                rows[index] = reordered(rows[index], towards: above, in: rows)
            }
            for index in rows.indices.reversed().dropFirst() {
                rows[index] = reordered(rows[index], towards: below, in: rows)
            }
        }
        return rows
    }

    /// Sorts a row by the average relative position of each type's neighbours in other rows. Types without such
    /// neighbours keep their place.
    private func reordered(_ row: [String], towards related: [String: [String]], in rows: [[String]]) -> [String] {
        var position: [String: Double] = [:]
        for other in rows {
            for (index, node) in other.enumerated() { position[node] = (Double(index) + 0.5) / Double(other.count) }
        }
        let keys = row.map { node -> Double in
            let values = (related[node] ?? []).compactMap { position[$0] }
            return values.isEmpty ? position[node] ?? 0 : values.reduce(0, +) / Double(values.count)
        }
        return zip(row, keys).enumerated()
            .sorted { $0.element.1 != $1.element.1 ? $0.element.1 < $1.element.1 : $0.offset < $1.offset }
            .map(\.element.0)
    }
}

/// Turns ordered rows into box origins.
private struct Positioner {
    let graph: LayerGraph
    let sizes: [String: CGSize]

    func place(_ rows: [[String]], top: Double) -> [String: CGPoint] {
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
        var y = top
        for (index, row) in rows.enumerated() {
            tops.append(y)
            let next = index + 1 < rows.count ? rows[index + 1] : []
            y += height(of: row) + gap(between: row, and: next, left: left)
        }
        clearLines(rows, tops: tops, left: &left)

        let minX = left.values.min() ?? 0
        var origins: [String: CGPoint] = [:]
        var rightmost = 0.0
        for (row, rowTop) in zip(rows, tops) {
            for node in row {
                let x = BoxMetrics.gridSize + (left[node] ?? 0) - minX
                origins[node] = CGPoint(x: x, y: rowTop)
                rightmost = max(rightmost, x + width(node))
            }
        }
        placeIsolated(graph.isolated, from: y, maxWidth: max(rightmost, AutoLayout.isolatedRowWidth), into: &origins)
        return origins
    }

    private func height(_ node: String) -> Double { sizes[node].map { Double($0.height) } ?? 0 }

    private func height(of row: [String]) -> Double { row.map(height).max() ?? 0 }

    /// Pushes every box that a relation line runs through sideways until the line passes it at `lineClearance`. The
    /// rest of the row on that side moves along, so the order and the gaps stay and boxes never overlap. A push never
    /// moves one of the line's own ends; a box between two ends in its own row cannot be cleared and stays.
    private func clearLines(_ rows: [[String]], tops: [Double], left: inout [String: Double]) {
        let rowOf = Dictionary(rows.enumerated().flatMap { index, row in row.map { ($0, index) } }, uniquingKeysWith: { first, _ in first })
        let lines = rows.joined().flatMap { node in
            (graph.neighbors[node] ?? []).filter { node < $0 && rowOf[$0] != nil }.sorted().map { (node, $0) }
        }
        var stuck: Set<[String]> = []
        for _ in 0..<(AutoLayout.clearingPushesPerType * rowOf.count) {
            let current = left
            let frame = { (node: String) in CGRect(x: current[node] ?? 0, y: tops[rowOf[node]!], width: width(node), height: height(node)) }
            guard let (line, blocker, span) = firstCollision(lines, rows: rows, rowOf: rowOf, frame: frame, skipping: stuck) else { return }
            let row = rows[rowOf[blocker]!]
            let index = row.firstIndex(of: blocker)!
            let box = frame(blocker)
            let right = Array(row[index...]), leftSide = Array(row[...index])
            let movesEnd = { (part: [String]) in part.contains(line.0) || part.contains(line.1) }
            var toRight = box.midX >= (span.lowerBound + span.upperBound) / 2
            if toRight && movesEnd(right) || !toRight && movesEnd(leftSide) { toRight.toggle() }
            if toRight && movesEnd(right) || !toRight && movesEnd(leftSide) {
                stuck.insert([line.0, line.1, blocker])
                continue
            }
            let shift = toRight ? span.upperBound + AutoLayout.lineClearance - box.minX : span.lowerBound - AutoLayout.lineClearance - box.maxX
            for node in toRight ? right : leftSide { left[node, default: 0] += shift }
        }
    }

    /// The first line that runs through a box other than its ends (with clearance), that box and the horizontal span
    /// of the line at the height of the box.
    private func firstCollision(
        _ lines: [(String, String)], rows: [[String]], rowOf: [String: Int], frame: (String) -> CGRect, skipping stuck: Set<[String]>
    ) -> ((String, String), String, ClosedRange<Double>)? {
        for line in lines {
            let rowRange = min(rowOf[line.0]!, rowOf[line.1]!)...max(rowOf[line.0]!, rowOf[line.1]!)
            for node in rowRange.flatMap({ rows[$0] }) where node != line.0 && node != line.1 && !stuck.contains([line.0, line.1, node]) {
                if let span = Self.span(from: frame(line.0), to: frame(line.1), through: frame(node)) {
                    return (line, node, span)
                }
            }
        }
        return nil
    }

    private static func runs(from: CGRect, to: CGRect, through box: CGRect) -> Bool {
        span(from: from, to: to, through: box) != nil
    }

    /// Horizontal extent of the line between two boxes at the height of a third box, if the line comes closer to that
    /// box than `lineClearance`. The line runs between the borders of its boxes, as drawn on the canvas.
    private static func span(from: CGRect, to: CGRect, through box: CGRect) -> ClosedRange<Double>? {
        let start = DiagramGeometry.border(of: from, towards: CGPoint(x: to.midX, y: to.midY))
        let end = DiagramGeometry.border(of: to, towards: CGPoint(x: from.midX, y: from.midY))
        let area = box.insetBy(dx: -AutoLayout.lineClearance, dy: -AutoLayout.lineClearance)
        guard let span = span(from: start, to: end, between: area.minY, and: area.maxY),
              span.upperBound > area.minX + tolerance, span.lowerBound < area.maxX - tolerance else { return nil }
        return span
    }

    /// Overlap below which a line counts as clear of a box, so rounding after a push does not count as a collision.
    private static let tolerance = 0.5

    /// Horizontal extent of the segment between the heights `minY` and `maxY`, or nil if it does not reach them.
    private static func span(from start: CGPoint, to end: CGPoint, between minY: Double, and maxY: Double) -> ClosedRange<Double>? {
        guard abs(end.y - start.y) > 0.001 else {
            return start.y >= minY && start.y <= maxY ? min(start.x, end.x)...max(start.x, end.x) : nil
        }
        let a = (minY - start.y) / (end.y - start.y), b = (maxY - start.y) / (end.y - start.y)
        let low = max(0, min(a, b)), high = min(1, max(a, b))
        guard low <= high else { return nil }
        let x0 = start.x + (end.x - start.x) * low, x1 = start.x + (end.x - start.x) * high
        return min(x0, x1)...max(x0, x1)
    }

    /// The smallest gap below a row (in grid steps) at which no line between the two rows runs through a box of
    /// either row other than its ends. Lines that run far sideways need a larger gap to get steep enough.
    private func gap(between row: [String], and next: [String], left: [String: Double]) -> Double {
        let lower = Set(next)
        let lines = row.flatMap { upper in (graph.neighbors[upper] ?? []).filter(lower.contains).sorted().map { (upper, $0) } }
        guard !lines.isEmpty else { return AutoLayout.verticalGap }
        let rowHeight = height(of: row)
        let boxes = row + next
        var gap = AutoLayout.verticalGap
        while gap < AutoLayout.maxVerticalGap {
            let top = { (node: String) in lower.contains(node) ? rowHeight + gap : 0 }
            let frame = { (node: String) in CGRect(x: left[node] ?? 0, y: top(node), width: width(node), height: height(node)) }
            if !lines.contains(where: { line in boxes.contains { $0 != line.0 && $0 != line.1 && Self.runs(from: frame(line.0), to: frame(line.1), through: frame($0)) } }) {
                return gap
            }
            gap += BoxMetrics.gridSize
        }
        return AutoLayout.maxVerticalGap
    }

    private func width(_ node: String) -> Double { sizes[node].map { Double($0.width) } ?? BoxMetrics.minWidth }

    /// Width a type claims in its row: its own box or, if wider, the span of its derived types. Neighbours keep
    /// out of that span, so the inheritance lines do not run through them.
    private func extent(_ node: String, left: [String: Double]) -> Double {
        let children = (graph.subtypes[node] ?? []).filter { left[$0] != nil }
        guard let first = children.map({ left[$0]! }).min(),
              let last = children.map({ left[$0]! + width($0) }).max() else { return width(node) }
        return max(width(node), last - first)
    }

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
            let margin = (extent(node, left: current) - width(node)) / 2
            let x = max(want ?? current[node] ?? 0, cursor + margin)
            placed.append(x)
            cursor = x + width(node) + margin + AutoLayout.horizontalGap
        }
        let deviations = zip(placed, wanted).compactMap { x, want in want.map { x - $0 } }
        let shift = deviations.isEmpty ? 0 : deviations.reduce(0, +) / Double(deviations.count)
        for (node, x) in zip(row, placed) {
            left[node] = x - shift
        }
    }

    /// Types without relations in rows below the rest, wrapped at `maxWidth`.
    private func placeIsolated(_ nodes: [String], from top: Double, maxWidth: Double, into origins: inout [String: CGPoint]) {
        var x = BoxMetrics.gridSize
        var y = top
        var rowHeight = 0.0
        for node in nodes {
            if x > BoxMetrics.gridSize, x + width(node) > maxWidth {
                x = BoxMetrics.gridSize
                y += rowHeight + AutoLayout.verticalGap
                rowHeight = 0
            }
            origins[node] = CGPoint(x: x, y: y)
            x += width(node) + AutoLayout.horizontalGap
            rowHeight = max(rowHeight, sizes[node]?.height ?? 0)
        }
    }
}
