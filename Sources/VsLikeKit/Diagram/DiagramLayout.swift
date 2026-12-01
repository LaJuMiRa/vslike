import CoreGraphics
import Foundation

/// Position of one type on a diagram. `x`/`y` are NaN for a type that still has to be placed by `AutoLayout`.
public struct TypePlacement: Codable, Sendable, Hashable {
    public let fullName: String
    public let x: Double
    public let y: Double
    public let collapsed: Bool

    public init(fullName: String, x: Double, y: Double, collapsed: Bool = false) {
        self.fullName = fullName
        self.x = x
        self.y = y
        self.collapsed = collapsed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        fullName = try c.decode(String.self, forKey: .fullName)
        x = try c.decodeIfPresent(Double.self, forKey: .x) ?? .nan
        y = try c.decodeIfPresent(Double.self, forKey: .y) ?? .nan
        collapsed = try c.decodeIfPresent(Bool.self, forKey: .collapsed) ?? false
    }

    public var isPlaced: Bool { !x.isNaN && !y.isNaN }

    public func moved(x: Double, y: Double) -> TypePlacement { TypePlacement(fullName: fullName, x: x, y: y, collapsed: collapsed) }

    public func toggled() -> TypePlacement { TypePlacement(fullName: fullName, x: x, y: y, collapsed: !collapsed) }
}

/// The layout file `<Name>.cdiagram.json` (or a `.cd` class diagram, see `ClassDiagramFile`): which types are shown
/// where, plus view settings. Types and members always come from the code; this file holds no code information.
public struct DiagramDocument: Codable, Sendable, Hashable {
    public static let fileExtension = ".cdiagram.json"

    public var version: Int = 1
    public var types: [TypePlacement] = []
    public var zoom: Double = 1
    public var offsetX: Double = 0
    public var offsetY: Double = 0
    public var showGrid = true
    public var snapToGrid = true

    public init(types: [TypePlacement] = []) {
        self.types = types
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        types = try c.decodeIfPresent([TypePlacement].self, forKey: .types) ?? []
        zoom = try c.decodeIfPresent(Double.self, forKey: .zoom) ?? 1
        offsetX = try c.decodeIfPresent(Double.self, forKey: .offsetX) ?? 0
        offsetY = try c.decodeIfPresent(Double.self, forKey: .offsetY) ?? 0
        showGrid = try c.decodeIfPresent(Bool.self, forKey: .showGrid) ?? true
        snapToGrid = try c.decodeIfPresent(Bool.self, forKey: .snapToGrid) ?? true
    }

    /// Whether the file is a diagram VsLike opens on its canvas (`.cdiagram.json` or `.cd`).
    public static func isDiagram(_ url: URL) -> Bool {
        url.lastPathComponent.hasSuffix(fileExtension) || ClassDiagramFile.isClassDiagram(url)
    }

    public static func name(of url: URL) -> String {
        let file = url.lastPathComponent
        if ClassDiagramFile.isClassDiagram(url) {
            return url.deletingPathExtension().lastPathComponent
        }
        return file.hasSuffix(fileExtension) ? String(file.dropLast(fileExtension.count)) : file
    }

    public static func load(_ url: URL) -> DiagramDocument {
        guard let data = try? Data(contentsOf: url) else {
            return DiagramDocument()
        }
        if ClassDiagramFile.isClassDiagram(url) {
            return (try? ClassDiagramFile.read(data)) ?? DiagramDocument()
        }
        let decoder = JSONDecoder()
        decoder.nonConformingFloatDecodingStrategy = .convertFromString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        return (try? decoder.decode(DiagramDocument.self, from: data)) ?? DiagramDocument()
    }

    public func jsonData() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.nonConformingFloatEncodingStrategy = .convertToString(positiveInfinity: "Infinity", negativeInfinity: "-Infinity", nan: "NaN")
        var data = try encoder.encode(self)
        data.append(UInt8(ascii: "\n"))
        return data
    }

    /// Saves as JSON, or into the `.cd` file (`types` describes types that are new on the diagram).
    public func save(to url: URL, types: [String: ClassDiagramFile.TypeInfo] = [:]) throws {
        if ClassDiagramFile.isClassDiagram(url) {
            let data = try ClassDiagramFile.write(self, existing: try? Data(contentsOf: url), types: types)
            try data.write(to: url, options: .atomic)
        } else {
            try jsonData().write(to: url, options: .atomic)
        }
    }

    public func find(_ fullName: String) -> TypePlacement? { types.first { $0.fullName == fullName } }

    public func with(_ placement: TypePlacement) -> DiagramDocument {
        var copy = self
        if let index = copy.types.firstIndex(where: { $0.fullName == placement.fullName }) {
            copy.types[index] = placement
        } else {
            copy.types.append(placement)
        }
        return copy
    }

    public func without(_ fullName: String) -> DiagramDocument {
        var copy = self
        copy.types.removeAll { $0.fullName == fullName }
        return copy
    }

    public func renamed(_ oldName: String, to newName: String) -> DiagramDocument {
        var copy = self
        copy.types = types.map { $0.fullName == oldName ? TypePlacement(fullName: newName, x: $0.x, y: $0.y, collapsed: $0.collapsed) : $0 }
        return copy
    }
}

/// Box sizes in diagram coordinates. Member lines use a monospaced font, so sizes depend only on character counts and
/// are identical on the canvas, in hit testing and in the exports.
public enum BoxMetrics {
    public static let fontSize = 12.0
    public static let charWidth = fontSize * 0.6
    public static let lineHeight = 18.0
    public static let headerHeight = 44.0
    public static let padding = 10.0
    public static let minWidth = 160.0
    public static let gridSize = 20.0

    public static func lines(_ type: DiagramType, collapsed: Bool) -> [String] {
        collapsed || type.isExternal ? [] : type.members.map(\.umlLine)
    }

    public static func size(_ type: DiagramType, collapsed: Bool) -> CGSize {
        let lines = lines(type, collapsed: collapsed)
        let longest = lines.map(\.count).max() ?? 0
        let header = max(Double(type.displayName.count) * charWidth * 1.2, Double(type.stereotype.count) * charWidth)
        let width = max(minWidth, max(header, Double(longest) * charWidth) + 2 * padding + 8)
        let height = headerHeight + (lines.isEmpty ? 0 : Double(lines.count) * lineHeight + padding)
        return CGSize(width: snap(width, up: true), height: height)
    }

    public static func snap(_ value: Double, up: Bool = false) -> Double {
        up ? (value / gridSize).rounded(.up) * gridSize : (value / gridSize).rounded() * gridSize
    }
}

/// A type box on the canvas.
public struct DiagramBox: Sendable, Equatable {
    public let type: DiagramType
    public let frame: CGRect
    public let collapsed: Bool

    public init(type: DiagramType, frame: CGRect, collapsed: Bool) {
        self.type = type
        self.frame = frame
        self.collapsed = collapsed
    }

    public var center: CGPoint { CGPoint(x: frame.midX, y: frame.midY) }

    /// Point where the line from the center towards `point` leaves the box.
    public func border(towards point: CGPoint) -> CGPoint {
        DiagramGeometry.border(of: frame, towards: point)
    }

    /// Index of the member line at a point inside the box, or nil for the header.
    public func memberIndex(at point: CGPoint) -> Int? {
        let offset = point.y - frame.minY - BoxMetrics.headerHeight
        guard !collapsed, offset >= 0 else {
            return nil
        }
        let index = Int(offset / BoxMetrics.lineHeight)
        return index < type.members.count ? index : nil
    }
}

public struct DiagramEdge: Sendable, Equatable {
    public let relation: DiagramRelation
    public let start: CGPoint
    public let end: CGPoint
}

public enum DiagramGeometry {
    /// Point where the line from the center of `frame` towards `point` leaves the frame; relation lines run between
    /// these points of their two boxes.
    public static func border(of frame: CGRect, towards point: CGPoint) -> CGPoint {
        let center = CGPoint(x: frame.midX, y: frame.midY)
        let dx = point.x - center.x
        let dy = point.y - center.y
        if abs(dx) < 0.001 && abs(dy) < 0.001 {
            return center
        }
        let sx = abs(dx) < 0.001 ? Double.greatestFiniteMagnitude : frame.width / 2 / abs(dx)
        let sy = abs(dy) < 0.001 ? Double.greatestFiniteMagnitude : frame.height / 2 / abs(dy)
        let scale = min(sx, sy)
        return CGPoint(x: center.x + dx * scale, y: center.y + dy * scale)
    }

    public static func boxes(model: DiagramModel, document: DiagramDocument) -> [DiagramBox] {
        let byName = Dictionary(model.types.map { ($0.fullName, $0) }, uniquingKeysWith: { first, _ in first })
        return document.types.compactMap { placement in
            guard placement.isPlaced, let type = byName[placement.fullName] else {
                return nil
            }
            let size = BoxMetrics.size(type, collapsed: placement.collapsed)
            return DiagramBox(type: type, frame: CGRect(x: placement.x, y: placement.y, width: size.width, height: size.height), collapsed: placement.collapsed)
        }
    }

    /// Relations whose both ends are on the diagram, as border-to-border segments.
    public static func edges(model: DiagramModel, boxes: [DiagramBox]) -> [DiagramEdge] {
        let byName = Dictionary(boxes.map { ($0.type.fullName, $0) }, uniquingKeysWith: { first, _ in first })
        return model.relations.compactMap { relation in
            guard relation.from != relation.to, let from = byName[relation.from], let to = byName[relation.to] else {
                return nil
            }
            return DiagramEdge(relation: relation, start: from.border(towards: to.center), end: to.border(towards: from.center))
        }
    }

    public static func bounds(_ boxes: [DiagramBox], margin: Double = 20) -> CGRect {
        guard let first = boxes.first else {
            return .zero
        }
        return boxes.dropFirst().reduce(first.frame) { $0.union($1.frame) }.insetBy(dx: -margin, dy: -margin)
    }
}
