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

    private func arrange(_ model: DiagramModel) -> (DiagramDocument, [String: CGRect]) {
        let document = DiagramDocument(types: model.types.map { TypePlacement(fullName: $0.fullName, x: .nan, y: .nan) })
        let arranged = AutoLayout.arrange(document, model: model, all: true)
        let frames = Dictionary(uniqueKeysWithValues: DiagramGeometry.boxes(model: model, document: arranged).map { ($0.type.fullName, $0.frame) })
        return (arranged, frames)
    }

    @Test func usedTypesStandBelowTheirUser() {
        let (_, frames) = arrange(model(["Shape", "Point"], [("Shape", "Point", .association)]))
        #expect(frames["Point"]!.minY > frames["Shape"]!.maxY)
    }

    @Test func typesWithoutRelationsComeAfterTheConnectedOnes() {
        let (_, frames) = arrange(model(["Base", "Derived", "Program"], [("Derived", "Base", .inheritance)]))
        #expect(frames["Program"]!.minY > frames["Derived"]!.maxY)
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

    @Test func neighboursMakeRoomForTheChildrenOfAWideFamily() {
        // Triangle has five subtypes; Rectangle must not stand above them, or their lines run through it.
        let names = ["Shape", "Rectangle", "Triangle", "T1", "T2", "T3", "T4", "T5"]
        let relations: [(String, String, RelationKind)] = [("Rectangle", "Shape", .inheritance), ("Triangle", "Shape", .inheritance)]
            + ["T1", "T2", "T3", "T4", "T5"].map { ($0, "Triangle", .inheritance) }
        let (_, frames) = arrange(model(names, relations))
        let children = ["T1", "T2", "T3", "T4", "T5"].map { frames[$0]! }
        let rectangle = frames["Rectangle"]!
        #expect(children.allSatisfy { $0.maxX < rectangle.minX || $0.minX > rectangle.maxX })
    }
}
