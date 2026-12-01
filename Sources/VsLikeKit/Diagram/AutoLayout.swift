import CoreGraphics
import Foundation

/// Layout for class diagrams. Each group of related types (connected component) is laid out on its own:
/// 1. Layers: base types and interfaces above the types that derive from them, used types (fields, properties) below
///    the type that uses them. Uses that would contradict the inheritance or form a cycle are left out.
/// 2. Order within a layer: each type moves towards the average position of its neighbours (several sweeps down and
///    up), which removes most line crossings.
/// 3. Positions: derived types are centered under their base and the other way round, without overlaps; rows are
///    only as far apart as their lines need (see `Positioner`).
/// Then the groups and the types without relations are packed into shelves of a width that keeps the diagram close
/// to a 16:10 landscape page. Existing positions stay; only unplaced types are arranged (or all of them with `all`).
public enum AutoLayout {
    /// Where base types stand relative to the types that derive from them.
    public enum Direction: Sendable {
        /// Base types above, derived and used types below.
        case vertical
        /// Base types left, derived and used types to the right.
        case horizontal
    }

    static let horizontalGap = 40.0
    static let verticalGap = 60.0
    /// Upper limit of the gap below a row whose lines run far sideways (see `Positioner.gap`); lines that would need
    /// more are cleared by pushing boxes aside.
    static let maxVerticalGap = 160.0
    static let sweeps = 4
    /// Space between packed groups.
    static let groupGap = 80.0
    /// Width to height ratio the packing aims for.
    static let aspectRatio = 1.6
    /// Distance a relation line keeps from boxes it does not connect (more than the grid snapping moves a box).
    static let lineClearance = 20.0
    /// Upper limit of boxes pushed aside per type, in case pushes keep creating new collisions.
    static let clearingPushesPerType = 20

    public static func arrange(_ document: DiagramDocument, model: DiagramModel, all: Bool, direction: Direction = .vertical) -> DiagramDocument {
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
        // The horizontal arrangement is the vertical one with x and y swapped: laid out with swapped sizes, then
        // turned back. The routing draws the trees of the result sideways, so the line checks stay valid.
        let horizontal = direction == .horizontal
        let layoutSizes = horizontal ? sizes.mapValues { CGSize(width: $0.height, height: $0.width) } : sizes
        let blocks = graph.components().map { component -> Block in
            guard component.count > 1 else {
                return Block(origins: [component[0]: .zero], size: sizes[component[0]]!)
            }
            let members = Set(component)
            let relations = model.relations.filter { members.contains($0.from) && members.contains($0.to) }
            let group = LayerGraph(nodes: component, relations: relations)
            let origins = Positioner(graph: group, sizes: layoutSizes, relations: relations).place(group.orderedRows())
            return Block(origins: horizontal ? origins.mapValues { CGPoint(x: $0.y, y: $0.x) } : origins, sizes: sizes)
        }
        let positions = pack(blocks, top: top)

        var result = document
        for (name, origin) in positions {
            let collapsed = document.find(name)?.collapsed ?? false
            result = result.with(TypePlacement(fullName: name, x: BoxMetrics.snap(origin.x), y: BoxMetrics.snap(origin.y), collapsed: collapsed))
        }
        return result
    }

    /// Box origins of one group, moved so that its bounding box starts at zero.
    struct Block {
        let origins: [String: CGPoint]
        let size: CGSize

        init(origins: [String: CGPoint], size: CGSize) {
            self.origins = origins
            self.size = size
        }

        init(origins: [String: CGPoint], sizes: [String: CGSize]) {
            let frames = origins.map { CGRect(origin: $0.value, size: sizes[$0.key]!) }
            let bounds = frames.dropFirst().reduce(frames[0]) { $0.union($1) }
            self.origins = origins.mapValues { CGPoint(x: $0.x - bounds.minX, y: $0.y - bounds.minY) }
            size = bounds.size
        }
    }

    /// Shelf packing: groups with relations first (largest first), then the single types, left to right, starting a
    /// new shelf when the next block would pass the target width.
    static func pack(_ blocks: [Block], top: Double) -> [String: CGPoint] {
        let ordered = blocks.enumerated().sorted { lhs, rhs in
            let (a, b) = (lhs.element, rhs.element)
            if (a.origins.count > 1) != (b.origins.count > 1) { return a.origins.count > 1 }
            let areaA = a.size.width * a.size.height, areaB = b.size.width * b.size.height
            return a.origins.count > 1 && areaA != areaB ? areaA > areaB : lhs.offset < rhs.offset
        }.map(\.element)
        let area = ordered.reduce(0.0) { $0 + ($1.size.width + groupGap) * ($1.size.height + groupGap) }
        let widest = ordered.map(\.size.width).max() ?? 0
        let targetWidth = max(widest, (area * aspectRatio).squareRoot())
        var origins: [String: CGPoint] = [:]
        var x = 0.0, y = top, shelfHeight = 0.0
        for block in ordered {
            if x > 0, x + block.size.width > targetWidth {
                x = 0
                y += shelfHeight + groupGap
                shelfHeight = 0
            }
            for (name, origin) in block.origins {
                origins[name] = CGPoint(x: BoxMetrics.gridSize + x + origin.x, y: y + origin.y)
            }
            x += block.size.width + groupGap
            shelfHeight = max(shelfHeight, block.size.height)
        }
        return origins
    }
}

/// The relations between the types to arrange as a layered graph.
struct LayerGraph {
    let nodes: [String]
    /// Edges from the upper to the lower type; acyclic.
    let below: [String: [String]]
    let above: [String: [String]]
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

    /// Groups of types connected by relations, each in the order of `nodes`; a type without relations is a group of
    /// its own.
    func components() -> [[String]] {
        var seen: Set<String> = []
        var result: [[String]] = []
        let members = Set(nodes)
        for node in nodes where !seen.contains(node) {
            var group: Set<String> = [node]
            var stack = [node]
            seen.insert(node)
            while let current = stack.popLast() {
                for next in neighbors[current] ?? [] where members.contains(next) && seen.insert(next).inserted {
                    group.insert(next)
                    stack.append(next)
                }
            }
            result.append(nodes.filter(group.contains))
        }
        return result
    }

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
