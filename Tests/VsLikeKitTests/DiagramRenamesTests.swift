import Foundation
import Testing
@testable import VsLikeKit

@Suite("Class diagram: following renamed types")
struct DiagramRenamesTests {
    private func type(_ name: String, in file: String, kind: DiagramTypeKind = .class) -> DiagramType {
        DiagramType(fullName: "Demo." + name, name: name, namespace: "Demo", kind: kind, filePaths: ["/p/" + file])
    }

    private func detect(_ previous: [DiagramType], _ fresh: [DiagramType], shown: Set<String>, existing: Set<String> = []) -> [String: String] {
        DiagramRenames.detect(previous: DiagramModel(types: previous, relations: []), fresh: DiagramModel(types: fresh, relations: []),
                              shown: shown, fileExists: { existing.contains($0) })
    }

    @Test func classRenamedInTheSameFile() {
        let renames = detect([type("Car", in: "Car.cs")], [type("Vehicle", in: "Car.cs")], shown: ["Demo.Car"], existing: ["/p/Car.cs"])
        #expect(renames == ["Demo.Car": "Demo.Vehicle"])
    }

    @Test func fileAndClassRenamedTogether() {
        let renames = detect([type("Car", in: "Car.cs"), type("Engine", in: "Engine.cs")],
                             [type("Vehicle", in: "Vehicle.cs"), type("Engine", in: "Engine.cs")],
                             shown: ["Demo.Car", "Demo.Engine"], existing: ["/p/Vehicle.cs", "/p/Engine.cs"])
        #expect(renames == ["Demo.Car": "Demo.Vehicle"])
    }

    @Test func twoPossibleNewTypesAreNotGuessed() {
        let renames = detect([type("Car", in: "Car.cs")], [type("Bus", in: "Car.cs"), type("Truck", in: "Car.cs")], shown: ["Demo.Car"], existing: ["/p/Car.cs"])
        #expect(renames.isEmpty)
    }

    @Test func aDeletedTypeIsNotARename() {
        #expect(detect([type("Car", in: "Car.cs")], [], shown: ["Demo.Car"]).isEmpty)
    }

    @Test func aNewTypeElsewhereWhileTheOldFileStillExistsIsNotARename() {
        let renames = detect([type("Car", in: "Car.cs")], [type("Truck", in: "Truck.cs")], shown: ["Demo.Car"], existing: ["/p/Car.cs", "/p/Truck.cs"])
        #expect(renames.isEmpty)
    }

    @Test func aDifferentKindIsNotARename() {
        let renames = detect([type("Car", in: "Car.cs")], [type("ICar", in: "Car.cs", kind: .interface)], shown: ["Demo.Car"], existing: ["/p/Car.cs"])
        #expect(renames.isEmpty)
    }
}
