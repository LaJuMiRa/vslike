import CoreGraphics
import Foundation

/// Layered layout for class diagrams:
/// 1. Layers: base types and interfaces above the types that derive from them, used types (fields, properties) below
///    the type that uses them. Uses that would contradict the inheritance or form a cycle are left out.
/// 2. Order within a layer: each type moves towards the average position of its neighbours (several sweeps down and
///    up), which removes most line crossings.
/// 3. Positions: derived types are centered under their base and the other way round, without overlaps.
/// Types without any relation are arranged in a block below. Existing positions stay; only unplaced types are arranged
/// (or all of them with `all`).
public enum AutoLayout {
    static let horizontalGap = 60.0
    static let verticalGap = 80.0
    /// Upper limit of the gap below a row whose lines run far sideways (see `Positioner.gap`).
    static let maxVerticalGap = 200.0
    static let sweeps = 4
    static let isolatedRowWidth = 1200.0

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

        let minX = left.values.min() ?? 0
        var origins: [String: CGPoint] = [:]
        var y = top
        var rightmost = 0.0
        for (index, row) in rows.enumerated() {
            for node in row {
                let x = BoxMetrics.gridSize + (left[node] ?? 0) - minX
                origins[node] = CGPoint(x: x, y: y)
                rightmost = max(rightmost, x + width(node))
            }
            let next = index + 1 < rows.count ? rows[index + 1] : []
            y += (row.map { sizes[$0]?.height ?? 0 }.max() ?? 0) + gap(between: row, and: next, left: left)
        }
        placeIsolated(graph.isolated, from: y, maxWidth: max(rightmost, AutoLayout.isolatedRowWidth), into: &origins)
        return origins
    }

    /// Gap below a row: wider when its lines to the next row run far sideways, so they get steeper and do not
    /// graze the neighbouring boxes.
    private func gap(between row: [String], and next: [String], left: [String: Double]) -> Double {
        let lower = Set(next)
        let center = { (node: String) in (left[node] ?? 0) + width(node) / 2 }
        let offsets = row.flatMap { upper in (graph.below[upper] ?? []).filter(lower.contains).map { abs(center($0) - center(upper)) } }
        return min(AutoLayout.maxVerticalGap, max(AutoLayout.verticalGap, (offsets.max() ?? 0) * 0.3))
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
