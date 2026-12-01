import CoreGraphics
import Foundation
import Testing
@testable import VsLikeKit

@Suite("Class diagram: automatic arrangement")
struct AutoLayoutTests {
    private func model(_ names: [String], _ relations: [(String, String, RelationKind)]) -> DiagramModel {
        DiagramModel(
            types: names.map { DiagramType(fullName: $0, name: $0, kind: $0.hasPrefix("I") ? .interface : .class) },
            relations: relations.map { DiagramRelation(from: $0.0, to: $0.1, kind: $0.2) }
        )
    }

    private func arrange(_ model: DiagramModel, _ direction: AutoLayout.Direction = .vertical) -> (DiagramDocument, [String: CGRect]) {
        let document = DiagramDocument(types: model.types.map { TypePlacement(fullName: $0.fullName, x: .nan, y: .nan) })
        let arranged = AutoLayout.arrange(document, model: model, all: true, direction: direction)
        let frames = Dictionary(uniqueKeysWithValues: DiagramGeometry.boxes(model: model, document: arranged).map { ($0.type.fullName, $0.frame) })
        return (arranged, frames)
    }

    @Test func usedTypesStandBelowTheirUser() {
        let (_, frames) = arrange(model(["Shape", "Point"], [("Shape", "Point", .association)]))
        #expect(frames["Point"]!.minY > frames["Shape"]!.maxY)
    }

    @Test func typesWithoutRelationsComeAfterTheConnectedOnes() {
        let (_, frames) = arrange(model(["Base", "Derived", "Program"], [("Derived", "Base", .inheritance)]))
        let family = frames["Base"]!.union(frames["Derived"]!)
        #expect(frames["Program"]!.minX > family.maxX || frames["Program"]!.minY > family.maxY)
    }

    @Test func singleDerivedTypeIsCenteredUnderItsBase() {
        let (_, frames) = arrange(model(["Aaa", "Base", "Derived"], [("Derived", "Base", .inheritance), ("Aaa", "Base", .association)]))
        let base = frames["Base"]!, derived = frames["Derived"]!
        #expect(abs(base.midX - derived.midX) <= BoxMetrics.gridSize)
    }

    @Test func childrenAreOrderedUnderTheirParentsToAvoidCrossings() {
        // Alphabetical order would put Y left of Z and cross both lines.
        let (_, frames) = arrange(model(["A", "B", "Y", "Z"], [("Z", "A", .inheritance), ("Y", "B", .inheritance)]))
        #expect(frames["Z"]!.midX < frames["Y"]!.midX)
    }

    @Test func boxesNeverOverlap() {
        let names = ["IVisitor", "Shape", "Circle", "Square", "Triangle", "AreaVisitor", "Point", "Color", "Program"]
        let relations: [(String, String, RelationKind)] = [
            ("Circle", "Shape", .inheritance), ("Square", "Shape", .inheritance), ("Triangle", "Shape", .inheritance),
            ("AreaVisitor", "IVisitor", .implementation), ("Shape", "Point", .composition), ("Shape", "Color", .association),
        ]
        let (arranged, frames) = arrange(model(names, relations))
        #expect(arranged.types.allSatisfy { $0.isPlaced })
        let all = Array(frames.values)
        for i in all.indices {
            for j in all.indices where j > i {
                #expect(!all[i].intersects(all[j]), "\(all[i]) overlaps \(all[j])")
            }
        }
        #expect(arranged.types.allSatisfy { $0.x.truncatingRemainder(dividingBy: BoxMetrics.gridSize) == 0 })
    }

    @Test func associationCyclesStillPlaceEveryType() {
        let (arranged, frames) = arrange(model(["A", "B"], [("A", "B", .association), ("B", "A", .association)]))
        #expect(arranged.types.allSatisfy { $0.isPlaced })
        #expect(!frames["A"]!.intersects(frames["B"]!))
    }

    @Test func inheritanceWinsOverAnOpposingAssociation() {
        // Derived also holds a Base field (decorator): Derived must still stand below Base.
        let (_, frames) = arrange(model(["Base", "Derived"], [("Derived", "Base", .inheritance), ("Derived", "Base", .association)]))
        #expect(frames["Derived"]!.minY > frames["Base"]!.maxY)
    }

    @Test func derivedTypesShareOneArrowToTheirBase() throws {
        let names = ["Shape", "Circle", "Square", "Triangle", "IVisitor", "Area", "Draw"]
        let relations: [(String, String, RelationKind)] = [
            ("Circle", "Shape", .inheritance), ("Square", "Shape", .inheritance), ("Triangle", "Shape", .inheritance),
            ("Area", "IVisitor", .implementation), ("Draw", "IVisitor", .implementation),
        ]
        let model = model(names, relations)
        let (arranged, frames) = arrange(model)
        let edges = DiagramGeometry.edges(model: model, boxes: DiagramGeometry.boxes(model: model, document: arranged))

        let heads = edges.filter(\.hasHead)
        #expect(heads.count == 2)
        let toShape = try #require(heads.first { $0.relation.to == "Shape" })
        // One vertical line into the bottom of the base, and every derived type joins it with vertical drops.
        #expect(toShape.start.x == toShape.end.x && abs(toShape.end.y - frames["Shape"]!.maxY) < 0.001)
        let drops = edges.filter { $0.relation.to == "Shape" && $0.start.y == frames[$0.relation.from]!.minY }
        #expect(Set(drops.map(\.relation.from)) == ["Circle", "Square", "Triangle"])
        #expect(drops.allSatisfy { $0.start.x == $0.end.x && $0.end.y == toShape.start.y })
    }

    @Test func relationsBetweenTheSameTypesAreOneLineWithAllRoleNames() {
        let model = DiagramModel(
            types: ["Application", "IShape"].map { DiagramType(fullName: $0, name: $0, kind: .class) },
            relations: [
                DiagramRelation(from: "Application", to: "IShape", kind: .association, label: "shapes", isMany: true),
                DiagramRelation(from: "Application", to: "IShape", kind: .association, label: "sortedShapes", isMany: true),
            ]
        )
        let (arranged, _) = arrange(model)
        let edges = DiagramGeometry.edges(model: model, boxes: DiagramGeometry.boxes(model: model, document: arranged))

        #expect(edges.count == 1)
        #expect(edges.first?.label?.text == "shapes [*], sortedShapes [*]")
    }

    /// The types and relations of a real student project (LastShape: shapes, factories, visitors, comparers) with the
    /// member count and longest member line of each type, so the boxes get their real widths and heights.
    private static let lastShapeTypes: [(String, Int, Int)] = [
        ("Application", 12, 45), ("AreaComparerAsc", 1, 38), ("AreaComparerDesc", 1, 38), ("Circle", 7, 106),
        ("CircleFactory", 4, 32), ("CircumferenceComparerAsc", 1, 38), ("CircumferenceComparerDesc", 1, 38),
        ("ColorRenderer", 9, 27), ("ConsolePoint", 5, 35), ("Frame", 3, 117), ("FrameFactory", 4, 32), ("IFactory", 3, 32),
        ("IShape", 5, 33), ("IVisitor", 9, 27), ("LLO", 3, 103), ("LLOFactory", 4, 32), ("LRO", 3, 103), ("LROFactory", 4, 32),
        ("MonoRenderer", 9, 27), ("Program", 1, 28), ("Pyramid", 6, 107), ("PyramidFactory", 4, 32), ("Rectangle", 9, 121),
        ("RectangleFactory", 4, 32), ("Shape", 13, 92), ("ShapeComparer", 5, 46), ("ShapeFactory", 0, 0), ("Trapez", 11, 114),
        ("TrapezFactory", 4, 32), ("Triangle", 6, 108), ("ULO", 3, 103), ("ULOFactory", 4, 32), ("URO", 3, 103),
        ("UROFactory", 4, 32), ("IComparer", 0, 0),
    ]

    private static let lastShapeRelations: [(String, String, RelationKind)] = [
        ("Application", "IShape", .association), ("Application", "IVisitor", .association),
        ("AreaComparerAsc", "IComparer", .implementation), ("AreaComparerDesc", "IComparer", .implementation),
        ("Circle", "Shape", .inheritance), ("CircleFactory", "IFactory", .implementation),
        ("CircumferenceComparerAsc", "IComparer", .implementation), ("CircumferenceComparerDesc", "IComparer", .implementation),
        ("ColorRenderer", "IVisitor", .implementation), ("Frame", "Rectangle", .inheritance), ("FrameFactory", "IFactory", .implementation),
        ("IShape", "ConsolePoint", .association), ("LLO", "Triangle", .inheritance), ("LLOFactory", "IFactory", .implementation),
        ("LRO", "Triangle", .inheritance), ("LROFactory", "IFactory", .implementation), ("MonoRenderer", "IVisitor", .implementation),
        ("Pyramid", "Triangle", .inheritance), ("PyramidFactory", "IFactory", .implementation), ("Rectangle", "Shape", .inheritance),
        ("RectangleFactory", "IFactory", .implementation), ("Shape", "IShape", .implementation), ("Shape", "ConsolePoint", .association),
        ("ShapeComparer", "AreaComparerAsc", .association), ("ShapeComparer", "CircumferenceComparerAsc", .association),
        ("ShapeComparer", "AreaComparerDesc", .association), ("ShapeComparer", "CircumferenceComparerDesc", .association),
        ("Trapez", "Shape", .inheritance), ("TrapezFactory", "IFactory", .implementation), ("Triangle", "Shape", .inheritance),
        ("ULO", "Triangle", .inheritance), ("ULOFactory", "IFactory", .implementation), ("URO", "Triangle", .inheritance),
        ("UROFactory", "IFactory", .implementation),
    ]

    /// The role names of LastShape's fields and properties (several per pair of types).
    private static let lastShapeRoles: [(String, String, String)] = [
        ("Application", "IShape", "shapes"), ("Application", "IShape", "sortedShapes"), ("Application", "IVisitor", "renderer"),
        ("IShape", "ConsolePoint", "Origin"), ("Shape", "ConsolePoint", "origin"), ("Shape", "ConsolePoint", "Origin"),
        ("ShapeComparer", "AreaComparerAsc", "AreaAsc"), ("ShapeComparer", "AreaComparerDesc", "AreaDesc"),
        ("ShapeComparer", "CircumferenceComparerAsc", "CircumferenceAsc"), ("ShapeComparer", "CircumferenceComparerDesc", "CircumferenceDesc"),
    ]

    private func lastShape() -> DiagramModel {
        DiagramModel(
            types: Self.lastShapeTypes.map { name, count, longest in
                // "+ <name>: x" is the member line; the first member is as long as the longest real one.
                let members = (0..<count).map { index in
                    DiagramMember(kind: .field, name: String(repeating: "m", count: index == 0 ? longest - 5 : 1), type: "x")
                }
                return DiagramType(fullName: name, name: name, kind: name.hasPrefix("I") ? .interface : .class, members: members)
            },
            relations: Self.lastShapeRelations.filter { $0.2 != .association }.map { DiagramRelation(from: $0.0, to: $0.1, kind: $0.2) }
                + Self.lastShapeRoles.map { DiagramRelation(from: $0.0, to: $0.1, kind: .association, label: $0.2, isMany: $0.2.hasSuffix("hapes")) }
        )
    }

    /// Pairs of boxes that overlap and lines that run through a box other than their two ends, as readable text.
    private func collisions(_ model: DiagramModel, _ direction: AutoLayout.Direction = .vertical) -> [String] {
        let boxes = DiagramGeometry.boxes(model: model, document: arrange(model, direction).0)
        var found: [String] = []
        for i in boxes.indices {
            for j in boxes.indices where j > i && boxes[i].frame.intersects(boxes[j].frame) {
                found.append("\(boxes[i].type.name) overlaps \(boxes[j].type.name)")
            }
        }
        for edge in DiagramGeometry.edges(model: model, boxes: boxes) {
            for box in boxes where box.type.fullName != edge.relation.from && box.type.fullName != edge.relation.to {
                let steps = Int(hypot(edge.end.x - edge.start.x, edge.end.y - edge.start.y))
                let hit = (0...max(steps, 1)).contains { step in
                    let t = Double(step) / Double(max(steps, 1))
                    return box.frame.contains(CGPoint(x: edge.start.x + (edge.end.x - edge.start.x) * t, y: edge.start.y + (edge.end.y - edge.start.y) * t))
                }
                if hit { found.append("\(edge.relation.from) → \(edge.relation.to) runs through \(box.type.name)") }
            }
        }
        let labels = DiagramGeometry.edges(model: model, boxes: boxes).compactMap(\.label)
        for (index, label) in labels.enumerated() {
            for other in labels[(index + 1)...] where label.frame.intersects(other.frame) {
                found.append("label \(label.text) overlaps label \(other.text)")
            }
            for box in boxes where box.frame.intersects(label.frame) {
                found.append("label \(label.text) overlaps \(box.type.name)")
            }
        }
        return found
    }

    @Test(arguments: [AutoLayout.Direction.vertical, .horizontal])
    func realProjectHasNoOverlapsAndNoLineOrLabelThroughABox(_ direction: AutoLayout.Direction) {
        #expect(collisions(lastShape(), direction) == [])
    }

    @Test(arguments: [(AutoLayout.Direction.vertical, 7000.0, 2400.0), (.horizontal, 3600.0, 3200.0)])
    func realProjectFitsALandscapePage(_ direction: AutoLayout.Direction, maxWidth: Double, maxHeight: Double) {
        // Before the groups were packed, LastShape spanned 12880 × 2692 pt in one long row per layer.
        let model = lastShape()
        let bounds = DiagramGeometry.bounds(DiagramGeometry.boxes(model: model, document: arrange(model, direction).0), margin: 0)
        #expect(bounds.width <= maxWidth)
        #expect(bounds.height <= maxHeight)
    }

    @Test func horizontalArrangementPutsBaseTypesLeftAndUsedTypesRight() {
        let (_, frames) = arrange(model(["Shape", "Circle", "Point"], [("Circle", "Shape", .inheritance), ("Shape", "Point", .association)]), .horizontal)
        #expect(frames["Circle"]!.minX > frames["Shape"]!.maxX)
        #expect(frames["Point"]!.minX > frames["Shape"]!.maxX)
    }

    @Test func horizontalArrangementSharesOneArrowEnteringTheBaseFromTheRight() throws {
        let model = model(["Shape", "Circle", "Square", "Triangle"], [("Circle", "Shape", .inheritance), ("Square", "Shape", .inheritance), ("Triangle", "Shape", .inheritance)])
        let (arranged, frames) = arrange(model, .horizontal)
        let edges = DiagramGeometry.edges(model: model, boxes: DiagramGeometry.boxes(model: model, document: arranged))

        let head = try #require(edges.filter(\.hasHead).first)
        #expect(edges.filter(\.hasHead).count == 1)
        #expect(head.start.y == head.end.y && abs(head.end.x - frames["Shape"]!.maxX) < 0.001)
        let drops = edges.filter { !$0.hasHead && $0.start.x == frames[$0.relation.from]!.minX }
        #expect(Set(drops.map(\.relation.from)) == ["Circle", "Square", "Triangle"])
        #expect(drops.allSatisfy { $0.start.y == $0.end.y && $0.end.x == head.start.x })
    }

    @Test func linesOfSiblingsAndLongRelationsKeepClearOfOtherBoxes() {
        // An interface with many implementations next to a wide family, and a use that spans several rows.
        let names = ["IVisitor", "Shape", "Circle", "Square", "Triangle", "AreaVisitor", "DrawVisitor", "SizeVisitor", "Point", "Program", "T1", "T2"]
        let relations: [(String, String, RelationKind)] = [
            ("Circle", "Shape", .inheritance), ("Square", "Shape", .inheritance), ("Triangle", "Shape", .inheritance),
            ("T1", "Triangle", .inheritance), ("T2", "Triangle", .inheritance),
            ("AreaVisitor", "IVisitor", .implementation), ("DrawVisitor", "IVisitor", .implementation), ("SizeVisitor", "IVisitor", .implementation),
            ("Program", "IVisitor", .association), ("Program", "Point", .association), ("T1", "Point", .association),
        ]
        #expect(collisions(model(names, relations)) == [])
    }
}
