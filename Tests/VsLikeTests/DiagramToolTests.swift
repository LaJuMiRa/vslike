import CoreGraphics
import Foundation
import Testing
@testable import VsLike
@testable import VsLikeKit

@MainActor
@Suite("Class diagram: tools, shortcuts and multiple selection")
struct DiagramToolTests {
    typealias Tool = DiagramEditorModel.Tool

    @Test func shortcutKeysSelectTools() {
        #expect(Tool.forKey("v") == .select)
        #expect(Tool.forKey("C") == .create(.class))
        #expect(Tool.forKey("i") == .create(.interface))
        #expect(Tool.forKey("r") == .create(.record))
        #expect(Tool.forKey("s") == .create(.struct))
        #expect(Tool.forKey("e") == .create(.enum))
        #expect(Tool.forKey("g") == .inherit)
        #expect(Tool.forKey("x") == nil)
    }

    @Test func everyToolHasItsShortcut() {
        let tools: [Tool] = [.select, .create(.class), .create(.interface), .create(.record), .create(.struct), .create(.enum), .inherit]
        #expect(tools.allSatisfy { Tool.forKey($0.shortcut) == $0 })
    }

    @Test func afterUseTheToolFallsBackToSelectUnlessItStaysActive() {
        #expect(Tool.create(.class).afterUse(staysActive: false) == .select)
        #expect(Tool.create(.class).afterUse(staysActive: true) == .create(.class))
        #expect(Tool.inherit.afterUse(staysActive: true) == .inherit)
    }

    private func box(_ name: String, _ x: Double, _ y: Double) -> DiagramBox {
        DiagramBox(type: DiagramType(fullName: name, name: name, kind: .class), frame: CGRect(x: x, y: y, width: 160, height: 60), collapsed: false)
    }

    @Test func selectionRectangleHitsEveryBoxItTouches() {
        let boxes = [box("A", 0, 0), box("B", 300, 0), box("C", 0, 300)]
        #expect(DiagramEditorModel.names(in: CGRect(x: 100, y: 20, width: 250, height: 20), boxes: boxes) == ["A", "B"])
        #expect(DiagramEditorModel.names(in: CGRect(x: 600, y: 600, width: 10, height: 10), boxes: boxes).isEmpty)
    }

    @Test func contextMenuActsOnTheWholeSelectionWhenTheClickedBoxIsPartOfIt() {
        let types = [box("A", 0, 0), box("B", 300, 0), box("C", 0, 300)].map(\.type)
        let targets = { (name: String, selected: Set<String>) in
            DiagramEditorModel.targets(of: types.first { $0.fullName == name }!, selected: selected, among: types).map(\.fullName)
        }
        #expect(targets("B", ["A", "B", "C"]) == ["A", "B", "C"])
        #expect(targets("A", ["A", "C"]) == ["A", "C"])
        #expect(targets("B", ["A", "C"]) == ["B"])
        #expect(targets("B", ["B"]) == ["B"])
        #expect(targets("B", []) == ["B"])
    }

    @Test func movingSeveralBoxesShiftsAllOfThemAndSnaps() {
        let layout = DiagramDocument(types: [
            TypePlacement(fullName: "A", x: 20, y: 40), TypePlacement(fullName: "B", x: 200, y: 40), TypePlacement(fullName: "C", x: 0, y: 0),
        ])
        let moved = DiagramEditorModel.moved(layout, names: ["A", "B", "Unknown"], by: CGSize(width: 43, height: -18), snap: true)
        #expect(moved.find("A")?.x == 60 && moved.find("A")?.y == 20)
        #expect(moved.find("B")?.x == 240 && moved.find("B")?.y == 20)
        #expect(moved.find("C")?.x == 0)
        #expect(moved.types.count == 3)
    }

    @Test func toolbarHintsAreOnByDefaultAndTheSwitchIsStored() throws {
        let suite = "vslike-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = Preferences(defaults: defaults)
        #expect(preferences.diagramToolbarHints)
        preferences.diagramToolbarHints = false
        #expect(!Preferences(defaults: defaults).diagramToolbarHints)
    }

    @Test func deleteConfirmationIsOnByDefaultAndTheSwitchIsStored() throws {
        let suite = "vslike-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = Preferences(defaults: defaults)
        #expect(preferences.diagramConfirmDelete)
        preferences.diagramConfirmDelete = false
        #expect(!Preferences(defaults: defaults).diagramConfirmDelete)
    }

    @Test func deletingSeveralTypesIsOneStepAndOneUndoBringsThemBack() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-delete-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Shapes" + DiagramDocument.fileExtension)
        try DiagramDocument(types: ["A", "B", "C"].map { TypePlacement(fullName: $0, x: 20, y: 20) }).save(to: url)
        let workspace = Workspace(preferences: Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!))
        let model = DiagramEditorModel(url: url, workspace: workspace)
        model.selectedNames = ["A", "B"]

        await model.deleteTypes(["A", "B"].map { DiagramType(fullName: $0, name: $0, kind: .class) })
        #expect(model.layout.types.map(\.fullName) == ["C"])
        #expect(model.selectedNames.isEmpty)

        await model.undo()
        #expect(Set(model.layout.types.map(\.fullName)) == ["A", "B", "C"])
        #expect(!model.canUndo)
    }

    @Test func removingSeveralTypesFromTheDiagramIsOneStep() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-remove-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Shapes" + DiagramDocument.fileExtension)
        try DiagramDocument(types: ["A", "B", "C"].map { TypePlacement(fullName: $0, x: 20, y: 20) }).save(to: url)
        let workspace = Workspace(preferences: Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!))
        let model = DiagramEditorModel(url: url, workspace: workspace)
        model.selectedNames = ["A", "B"]

        model.removeFromDiagram(["A", "B"])
        #expect(model.layout.types.map(\.fullName) == ["C"])
        #expect(model.selectedNames.isEmpty)

        await model.undo()
        #expect(Set(model.layout.types.map(\.fullName)) == ["A", "B", "C"])
        #expect(!model.canUndo)
    }
}
