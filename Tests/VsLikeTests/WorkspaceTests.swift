import AppKit
import Foundation
import Testing
@testable import VsLike
@testable import VsLikeKit

/// Copies a sample from engine/tests/TestAssets into a temporary folder and restores it.
@MainActor
enum Samples {
    static let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func copy(_ name: String) async throws -> URL {
        let target = RealPath.resolve(FileManager.default.temporaryDirectory).appendingPathComponent("vslike-app-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: repository.appendingPathComponent("engine/tests/TestAssets/\(name)"), to: target)
        let solution = try FileManager.default.contentsOfDirectory(atPath: target.path).first { $0.hasSuffix(".slnx") }!
        try await CommandRunner.dotnet(language: "en").runChecked(["restore", target.appendingPathComponent(solution).path])
        return target
    }

    /// Polls until the condition holds or the timeout passes.
    static func wait(_ seconds: Double = 60, _ condition: @MainActor () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return condition()
    }
}

@MainActor
@Suite("App workspace against the real engine", .serialized)
struct WorkspaceTests {
    let preferences = Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!)

    private func openSample(_ name: String = "ThreeProjects") async throws -> (Workspace, URL) {
        let folder = try await Samples.copy(name)
        let workspace = Workspace(preferences: preferences)
        workspace.confirmSaveHandler = { _ in .discard }
        await workspace.open(folder)
        #expect(workspace.engineStatus == .ready, "engine: \(workspace.engineStatus) \(workspace.output.lines(in: .engine).map(\.text))")
        return (workspace, folder)
    }

    @Test(.timeLimit(.minutes(3)))
    func open_folderPicksTheSolutionBuildsTreeAndSelectsStartupProject() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }

        #expect(workspace.solution?.projects.count == 3)
        #expect(workspace.tree.map(\.name).prefix(3) == ["App", "Lib1", "Lib2"])
        #expect(workspace.build.startupProjectName == "App")
        #expect(workspace.projects.count == 3)
        _ = await workspace.closeAll()
    }

    /// A change in one file shows the problems it causes in other, closed files (and clears them again).
    @Test(.timeLimit(.minutes(3)))
    func editing_reportsProblemsInDependentFilesThatAreNotOpen() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("App/Program.cs").path
        let document = try #require(workspace.openFile(folder.appendingPathComponent("Lib1/Car.cs")))
        #expect(!workspace.openDocuments.contains { $0.path == program })
        #expect(!workspace.diagnostics.diagnostics(for: program).contains { $0.severity == .error })

        let range = (document.text as NSString).range(of: "public string Drive()")
        document.replace(range, with: "public string Ride()")
        let reported = await Samples.wait(15) { workspace.diagnostics.diagnostics(for: program).contains { $0.code == "CS1061" } }
        #expect(reported)
        #expect(workspace.diagnostics.all.contains { $0.filePath == program && $0.code == "CS1061" })

        document.undoManager.undo()
        let cleared = await Samples.wait(15) { !workspace.diagnostics.diagnostics(for: program).contains { $0.severity == .error } }
        #expect(cleared)
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func editing_publishesLiveDiagnosticsAndQuickActionFixesThem() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try #require(workspace.openFile(folder.appendingPathComponent("Lib1/Car.cs")))

        let range = (document.text as NSString).range(of: "=> $\"{Name}: {_engine.Start()}\";")
        document.replace(range, with: "=> Honk();")
        let reported = await Samples.wait { workspace.diagnostics.diagnostics(for: document.path).contains { $0.code == "CS0103" } }
        #expect(reported)
        #expect(document.isDirty)

        let offset = (document.text as NSString).range(of: "Honk").location
        let actions = await workspace.codeActions(document, range: NSRange(location: offset, length: 4))
        // "Generate method 'Honk'" (the title follows the system language).
        let generate = try #require(actions.first { $0.title.contains("Honk") && !$0.title.lowercased().contains("lokal") && !$0.title.lowercased().contains("local") })
        await workspace.perform(generate)

        #expect(document.text.contains("private string Honk()"))
        let cleared = await Samples.wait { !workspace.diagnostics.diagnostics(for: document.path).contains { $0.code == "CS0103" } }
        #expect(cleared)
        document.undoManager.undo()
        #expect(!document.text.contains("private string Honk()"))
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(4)))
    func styleCop_toggleIsPersistedAndFixAllCleansTheFile() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try #require(workspace.openFile(folder.appendingPathComponent("Lib2/Engine.cs")))
        document.replace(NSRange(location: 0, length: document.storage.length), with: document.text.replacingOccurrences(of: "{\n", with: "{   \n"))

        await workspace.toggleStyleCop()
        #expect(workspace.styleCopEnabled)
        #expect(SolutionSettings.load(for: workspace.solutionURL!).styleCopEnabled == true)
        let found = await Samples.wait { workspace.diagnostics.diagnostics(for: document.path).contains { $0.code == "SA1028" } }
        #expect(found)

        await workspace.fixAllStyleCop(in: document)

        #expect(!document.text.contains("{   \n"))
        // SA1600: the undocumented property gets a comment in StyleCop's wording.
        #expect(document.text.contains("/// Gets or initializes the horsepower."))
        #expect(!workspace.diagnostics.diagnostics(for: document.path).contains { $0.code == "SA1600" })
        #expect(workspace.diagnostics.diagnostics(for: document.path).filter(\.isStyleCop).count < 3)
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func styleCopSettings_createdWithCompanyAndUsedForTheFileHeader() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        preferences.styleCopCompanyName = "Acme"
        await workspace.toggleStyleCop()

        await workspace.openStyleCopSettings()

        let settings = folder.appendingPathComponent("stylecop.json")
        #expect(try String(contentsOf: settings, encoding: .utf8).contains("\"companyName\" : \"Acme\""))
        #expect(workspace.activeDocument?.name == "stylecop.json")
        let document = try #require(workspace.openFile(folder.appendingPathComponent("Lib2/Engine.cs")))
        let found = await Samples.wait { workspace.diagnostics.diagnostics(for: document.path).contains { $0.code == "SA1633" } }
        #expect(found)
        await workspace.fixAllStyleCop(in: document)
        #expect(document.text.contains("Copyright (c) Acme. All rights reserved."))
        #expect(!document.text.contains("PlaceholderCompany"))
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func diagram_outsideEveryProjectCreatesTypesInTheStartupProject() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        // An older diagram next to the solution file.
        let model = DiagramEditorModel(url: folder.appendingPathComponent("Sample.cdiagram.json"), workspace: workspace)
        await model.refresh()

        await model.createType(.class, name: "Engine", at: CGPoint(x: 40, y: 40))

        let file = folder.appendingPathComponent("App/Engine.cs")
        let text = try String(contentsOf: file, encoding: .utf8)
        #expect(text.contains("namespace Sample.App\n{"))  // RootNamespace of App.csproj
        #expect(text.contains("    public class Engine"))
        #expect(!FileManager.default.fileExists(atPath: folder.appendingPathComponent("Engine.cs").path))
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func diagram_createsTypeAddsMemberAndUndoesBoth() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        await workspace.openSolutionDiagram()
        guard case let .diagram(diagram) = workspace.activeTab else {
            Issue.record("no diagram tab")
            return
        }
        let loaded = await Samples.wait { diagram.boxes.count == 2 }
        #expect(loaded)
        // The diagram is a .cd file in the startup project, next to Program.cs.
        #expect(diagram.url.path == folder.appendingPathComponent("App/App.cd").path)
        #expect(FileManager.default.fileExists(atPath: folder.appendingPathComponent("App/App.cd").path))
        #expect(diagram.newTypeFolder.path == folder.appendingPathComponent("App").path)

        let lib1 = folder.appendingPathComponent("Lib1")
        let model = DiagramEditorModel(url: lib1.appendingPathComponent("Lib1.cd"), workspace: workspace)
        await model.refresh()
        await model.createType(.class, name: "Truck", at: CGPoint(x: 400, y: 40))
        let truckFile = lib1.appendingPathComponent("Truck.cs")
        #expect(try String(contentsOf: truckFile, encoding: .utf8).contains("namespace Lib1\n{"))
        let truck = try #require(model.model.find("Lib1.Truck"))
        await model.addMember(to: truck, kind: .property, text: "+ Wheels: int")
        #expect(try String(contentsOf: truckFile, encoding: .utf8).contains("public int Wheels { get; set; }"))
        // Only a name: public and int by default.
        await model.addMember(to: try #require(model.model.find("Lib1.Truck")), kind: .field, text: "Count")
        #expect(try String(contentsOf: truckFile, encoding: .utf8).contains("public int Count;"))
        let car = try #require(model.model.find("Lib1.Car"))
        await model.connect(from: "Lib1.Truck", to: car.fullName)
        #expect(try String(contentsOf: truckFile, encoding: .utf8).contains("class Truck : Car"))

        // Zoom and scroll position are written once, after the gestures stop.
        let layoutFile = lib1.appendingPathComponent("Lib1.cd")
        let savedLayout = try String(contentsOf: layoutFile, encoding: .utf8)
        model.setView(zoom: 1.5, offset: CGPoint(x: 10, y: 20))
        model.setView(zoom: 1.7, offset: CGPoint(x: 30, y: 40))
        #expect(try String(contentsOf: layoutFile, encoding: .utf8) == savedLayout)
        let viewSaved = await Samples.wait { model.layout.zoom == 1.7 }
        #expect(viewSaved)

        await model.undo()
        await model.undo()
        await model.undo()
        #expect(try !String(contentsOf: truckFile, encoding: .utf8).contains("Wheels"))
        await model.undo()
        #expect(!FileManager.default.fileExists(atPath: truckFile.path))
        await model.redo()
        #expect(FileManager.default.fileExists(atPath: truckFile.path))
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func diagram_deletesSeveralSelectedTypesWithoutAskingAndOneUndoRestoresThem() async throws {
        let folder = try await Samples.copy("ThreeProjects")
        defer { try? FileManager.default.removeItem(at: folder) }
        // Two of the deleted types share a file with a type that stays.
        let shapes = folder.appendingPathComponent("Lib1/Shapes.cs")
        try "namespace Lib1\n{\n    public class Circle\n    {\n    }\n\n    public class Square\n    {\n    }\n\n    public class Keep\n    {\n    }\n}\n"
            .write(to: shapes, atomically: true, encoding: .utf8)
        let carFile = folder.appendingPathComponent("Lib1/Car.cs")
        let carSource = try String(contentsOf: carFile, encoding: .utf8)
        preferences.diagramConfirmDelete = false
        let workspace = Workspace(preferences: preferences)
        workspace.confirmSaveHandler = { _ in .discard }
        await workspace.open(folder)
        #expect(workspace.engineStatus == .ready)
        let model = DiagramEditorModel(url: folder.appendingPathComponent("Lib1/Lib1.cd"), workspace: workspace)
        await model.refresh()
        let types = try ["Lib1.Circle", "Lib1.Square", "Lib1.Car"].map { try #require(model.model.find($0)) }

        await model.deleteTypes(types)
        let afterDelete = try String(contentsOf: shapes, encoding: .utf8)
        #expect(!afterDelete.contains("Circle") && !afterDelete.contains("Square") && afterDelete.contains("class Keep"))
        #expect(!((try? String(contentsOf: carFile, encoding: .utf8))?.contains("class Car") ?? false))

        await model.undo()
        let restored = try String(contentsOf: shapes, encoding: .utf8)
        #expect(restored.contains("class Circle") && restored.contains("class Square") && restored.contains("class Keep"))
        #expect(try String(contentsOf: carFile, encoding: .utf8) == carSource)
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func diagram_followsAClassRenamedTogetherWithItsFile() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let lib1 = folder.appendingPathComponent("Lib1")
        let diagramFile = lib1.appendingPathComponent("Lib1.cd")
        let setup = DiagramEditorModel(url: diagramFile, workspace: workspace)
        await setup.refresh()
        setup.addExisting(["Lib1.Car"])
        workspace.openDiagram(diagramFile)
        guard case let .diagram(model) = workspace.activeTab else {
            Issue.record("no diagram tab")
            return
        }
        #expect(await Samples.wait(10) { model.boxes.contains { $0.type.fullName == "Lib1.Car" } })
        let position = try #require(model.layout.find("Lib1.Car"))

        // Renamed outside the app, as in the Finder or by another editor: only the folder watcher notices it.
        let car = lib1.appendingPathComponent("Car.cs")
        try String(contentsOf: car, encoding: .utf8).replacingOccurrences(of: "class Car", with: "class Vehicle")
            .write(to: car, atomically: true, encoding: .utf8)
        try FileManager.default.moveItem(at: car, to: lib1.appendingPathComponent("Vehicle.cs"))

        #expect(await Samples.wait(10) { model.boxes.contains { $0.type.fullName == "Lib1.Vehicle" } })
        #expect(model.layout.find("Lib1.Vehicle")?.x == position.x && model.layout.find("Lib1.Vehicle")?.y == position.y)
        let saved = try String(contentsOf: diagramFile, encoding: .utf8)
        #expect(saved.contains("Name=\"Lib1.Vehicle\"") && saved.contains("<FileName>Vehicle.cs</FileName>"))
        #expect(!saved.contains("Car"))
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func diagram_keepsATypeWhoseFileWasRenamed() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let lib1 = folder.appendingPathComponent("Lib1")
        let diagramFile = lib1.appendingPathComponent("Lib1.cd")
        let model = DiagramEditorModel(url: diagramFile, workspace: workspace)
        await model.refresh()
        model.addExisting(["Lib1.Car"])
        #expect(model.boxes.contains { $0.type.fullName == "Lib1.Car" })
        #expect(try String(contentsOf: diagramFile, encoding: .utf8).contains("<FileName>Car.cs</FileName>"))

        await workspace.rename(lib1.appendingPathComponent("Car.cs"), to: "Vehicle.cs")
        await model.refresh()

        #expect(model.model.find("Lib1.Car")?.filePaths == [lib1.appendingPathComponent("Vehicle.cs").path])
        #expect(model.boxes.contains { $0.type.fullName == "Lib1.Car" })
        let saved = try String(contentsOf: diagramFile, encoding: .utf8)
        #expect(saved.contains("<FileName>Vehicle.cs</FileName>") && !saved.contains("Car.cs"))
        // Reopened from disk, the type is still on the diagram.
        let reopened = DiagramEditorModel(url: diagramFile, workspace: workspace)
        await reopened.refresh()
        #expect(reopened.boxes.contains { $0.type.fullName == "Lib1.Car" })
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func diagram_opensCdFileWithItsPositionsAndFindsTheEnclosingSolution() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("Lib1/Model.cd")
        try """
        <?xml version="1.0" encoding="utf-8"?>
        <ClassDiagram MajorVersion="1" MinorVersion="1">
          <Class Name="Lib1.Car">
            <Position X="2" Y="1" Width="1.5" />
            <TypeIdentifier><HashCode>AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=</HashCode><FileName>Car.cs</FileName></TypeIdentifier>
          </Class>
        </ClassDiagram>
        """.write(to: url, atomically: true, encoding: .utf8)

        #expect(AppDelegate.enclosingSolution(of: url)?.lastPathComponent == "Sample.slnx")
        #expect(workspace.openFile(url) == nil)
        guard case let .diagram(diagram) = workspace.activeTab else {
            Issue.record("no diagram tab")
            return
        }
        let loaded = await Samples.wait { diagram.boxes.contains { $0.type.fullName == "Lib1.Car" } }
        #expect(loaded)
        let car = try #require(diagram.boxes.first { $0.type.fullName == "Lib1.Car" })
        #expect(car.frame.minX == 192)
        #expect(car.frame.minY == 96)
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(4)))
    func run_andDebug_startTheProgramInATerminalTabAndStopAtTheFirstLine() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }

        workspace.build.startWithoutDebugging()
        let ran = await Samples.wait(40) { workspace.terminals.sessions.contains { $0.isRun && !$0.isRunning } }
        #expect(ran, "sessions: \(workspace.terminals.sessions.map { "\($0.title) running=\($0.isRunning) pid=\($0.processID)" }) status: \(workspace.status.text)")
        #expect(workspace.terminals.sessions.first { $0.isRun }?.exitCode == 0)
        #expect(workspace.bottomTab == .terminal)

        let program = try #require(workspace.openFile(folder.appendingPathComponent("App/Program.cs")))
        program.toggleBreakpoint(line: 3)
        workspace.debugger.breakpointsChanged(in: program)
        await workspace.debugger.start()
        let stopped = await Samples.wait(120) { workspace.debugger.isStopped }
        #expect(stopped)
        #expect(workspace.debugger.frames.first?.line == 3)
        #expect(workspace.bottomTab == .debug)
        let debugTab = try #require(workspace.terminals.sessions.last)
        #expect(debugTab.isRun && debugTab.isRunning)

        await workspace.debugger.resume()
        #expect(workspace.bottomTab == .terminal)
        let finished = await Samples.wait(30) { !debugTab.isRunning }
        #expect(finished, "active=\(workspace.debugger.isActive) stopped=\(workspace.debugger.isStopped) reason=\(workspace.debugger.stopReason ?? "") console=\(workspace.debugger.console.map(\.text))")
        #expect(debugTab.exitCode == 0)
        await workspace.debugger.stop()
        _ = await workspace.closeAll()
    }

    /// Settings › Run › Separate window: the program runs in its own window, not in a panel tab; closing the window
    /// removes the session (#23).
    @Test(.timeLimit(.minutes(4)))
    func run_inASeparateWindow_keepsThePanelFreeAndClosingTheWindowEndsTheSession() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(workspace.preferences.runTarget == .panel)
        #expect(workspace.preferences.externalTerminal.lastPathComponent == "Terminal.app")
        workspace.preferences.runTarget = .window
        defer { workspace.preferences.runTarget = .panel }

        workspace.build.startWithoutDebugging()
        let ran = await Samples.wait(40) { workspace.terminals.sessions.contains { $0.isRun && !$0.isRunning } }
        #expect(ran, "status: \(workspace.status.text)")
        let session = try #require(workspace.terminals.sessions.first { $0.isRun })
        #expect(session.isWindowed)
        #expect(session.exitCode == 0)
        #expect(!workspace.terminals.panelSessions.contains { $0.id == session.id })
        let window = try #require(session.view.window)
        #expect(window.title == session.title)
        #expect(window.isVisible)

        window.performClose(nil)
        #expect(!workspace.terminals.sessions.contains { $0.id == session.id })
        #expect(!window.isVisible)
        _ = await workspace.closeAll()
    }

    /// Settings › Run › Terminal app: Debug cannot attach through another app and runs in a separate window (#23).
    @Test(.timeLimit(.minutes(4)))
    func debug_withATerminalApp_runsInASeparateWindowAndStopsAtTheBreakpoint() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.preferences.runTarget = .external
        defer { workspace.preferences.runTarget = .panel }

        let program = try #require(workspace.openFile(folder.appendingPathComponent("App/Program.cs")))
        program.toggleBreakpoint(line: 3)
        workspace.debugger.breakpointsChanged(in: program)
        await workspace.debugger.start()
        let stopped = await Samples.wait(120) { workspace.debugger.isStopped }
        #expect(stopped, "alert: \(workspace.alert?.message ?? "-") console: \(workspace.debugger.console.map(\.text))")
        #expect(workspace.debugger.frames.first?.line == 3)
        let debugTab = try #require(workspace.terminals.sessions.last)
        #expect(debugTab.isWindowed)

        await workspace.debugger.resume()
        let finished = await Samples.wait(30) { !debugTab.isRunning }
        #expect(finished)
        #expect(debugTab.exitCode == 0)
        await workspace.debugger.stop()
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(4)))
    func build_reportsErrorsInProblemsAndSucceedsAfterFix() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let program = folder.appendingPathComponent("App/Program.cs")
        let original = try String(contentsOf: program, encoding: .utf8)
        try (original + "\nint broken = \"text\";\n").write(to: program, atomically: true, encoding: .utf8)

        let failed = await workspace.build.run(.build)
        #expect(failed?.succeeded == false)
        #expect(workspace.diagnostics.build.contains { $0.code == "CS0029" && $0.filePath == program.path })
        #expect(workspace.status.style == .error)

        try original.write(to: program, atomically: true, encoding: .utf8)
        let fixed = await workspace.build.run(.build)
        #expect(fixed?.succeeded == true)
        #expect(workspace.status.style == .success)
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(4)))
    func tests_discoverAndRunInTheCalcSample() async throws {
        let (workspace, folder) = try await openSample("WithTests")
        defer { try? FileManager.default.removeItem(at: folder) }
        #expect(workspace.tests.testProjects.map(\.name) == ["Calc.Tests"])

        workspace.tests.run()
        let finished = await Samples.wait(180) { !workspace.tests.isBusy && !workspace.tests.results.isEmpty }

        #expect(finished)
        #expect(workspace.tests.passedCount == 3)
        #expect(workspace.tests.failedCount == 1)
        let tree = workspace.tests.tree
        #expect(tree.first?.outcome == .failed)
        _ = await workspace.closeAll()
    }

    @Test(.timeLimit(.minutes(3)))
    func applyEdit_changesClosedFilesOnDiskAndOpenDocumentsUndoably() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let car = folder.appendingPathComponent("Lib1/Car.cs")
        let engineFile = folder.appendingPathComponent("Lib2/Engine.cs")
        let document = try #require(workspace.openFile(car))
        let openOffset = (document.text as NSString).range(of: "Car\";").location
        let closedText = try String(contentsOf: engineFile, encoding: .utf8)
        let closedOffset = (closedText as NSString).range(of: "100").location

        await workspace.apply(WorkspaceEdit(files: [
            FileEdit(filePath: car.path, edits: [TextEdit(start: openOffset, length: 3, newText: "Auto")]),
            FileEdit(filePath: engineFile.path, edits: [TextEdit(start: closedOffset, length: 3, newText: "150")]),
        ]), actionName: "Test")

        #expect(document.text.contains("\"Auto\";"))
        #expect(try String(contentsOf: engineFile, encoding: .utf8).contains("= 150;"))
        document.undoManager.undo()
        #expect(document.text.contains("\"Car\";"))
        _ = await workspace.closeAll()
    }

    /// Drives the real editor against the engine: `pub` + Tab after the list opened on `p`, and Return in `Test(){|}`.
    @Test(.timeLimit(.minutes(3)))
    func editor_completionReplacesTypedPrefixAndReturnMovesBraceDown() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try #require(workspace.openFile(folder.appendingPathComponent("Lib1/Car.cs")))
        let (scroll, editor) = CodeTextView.make(document: document, workspace: workspace)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = scroll
        window.makeFirstResponder(editor)

        let anchor = (document.text as NSString).range(of: "    public string Name").location
        editor.setSelectedRange(NSRange(location: anchor, length: 0))
        editor.insertText("    \n", replacementRange: editor.selectedRange())
        editor.setSelectedRange(NSRange(location: anchor + 4, length: 0))
        editor.insertText("p", replacementRange: editor.selectedRange())
        #expect(await Samples.wait(30) { editor.completionList != nil })
        editor.insertText("u", replacementRange: editor.selectedRange())
        editor.insertText("b", replacementRange: editor.selectedRange())
        let item = try #require(editor.completionList?.items.first { $0.displayText == "public" })
        editor.commitCompletion(item)
        #expect(await Samples.wait(10) { document.text.contains("    public\n    public string Name") })
        #expect(!document.text.contains("publicub"))

        let member = (document.text as NSString).range(of: "    public string Name").location
        editor.insertText("    public void Test()\n", replacementRange: NSRange(location: member, length: 0))
        editor.setSelectedRange(NSRange(location: member + 22, length: 0))
        editor.insertText("{", replacementRange: editor.selectedRange())
        editor.insertNewline(nil)
        #expect(document.text.contains("    public void Test()\n    {\n        \n    }\n"), "\(document.text)")
        _ = await workspace.closeAll()
    }

    /// Only Tab and Return take a suggestion; space, `.`, `;` and the like close the list and stay as typed (#21).
    @Test(.timeLimit(.minutes(3)))
    func editor_completionCommitsOnlyWithTabOrReturn() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try #require(workspace.openFile(folder.appendingPathComponent("Lib1/Car.cs")))
        let (scroll, editor) = CodeTextView.make(document: document, workspace: workspace)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = scroll
        window.makeFirstResponder(editor)
        let anchor = (document.text as NSString).range(of: "    public string Name").location
        editor.setSelectedRange(NSRange(location: anchor, length: 0))
        editor.insertText("    \n", replacementRange: editor.selectedRange())
        func typeWithOpenList(_ word: String) async -> Bool {
            editor.setSelectedRange(NSRange(location: anchor + 4, length: 0))
            for character in word {
                editor.insertText(String(character), replacementRange: editor.selectedRange())
                if !(await Samples.wait(30) { editor.completion.isVisible }) { return false }
            }
            return editor.completion.selected != nil
        }
        func clearLine() {
            let line = (document.text as NSString).lineRange(for: NSRange(location: anchor, length: 0))
            editor.dismissCompletion()
            editor.insertText("    \n", replacementRange: line)
        }

        for typed in [" ", ".", ";", "("] {
            #expect(await typeWithOpenList("pu"))
            editor.insertText(typed, replacementRange: editor.selectedRange())
            #expect(!editor.completion.isVisible, "list still open after \(typed)")
            let line = (document.text as NSString).substring(with: (document.text as NSString).lineRange(for: NSRange(location: anchor, length: 0)))
            #expect(line.hasPrefix("    pu\(typed)"), "\(typed): \(line)")
            clearLine()
        }

        #expect(await typeWithOpenList("pu"))
        let item = try #require(editor.completion.selected)
        let tab = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil, characters: "\t", charactersIgnoringModifiers: "\t", isARepeat: false, keyCode: 48))
        editor.keyDown(with: tab)
        #expect(await Samples.wait(10) { document.text.contains("    \(item.displayText)\n") })
        _ = await workspace.closeAll()
    }

    /// The completion list closes when the caret leaves the word, when a late answer arrives after the caret moved,
    /// and when the editor leaves the window (tab switch). It used to stay open over the whole app.
    @Test(.timeLimit(.minutes(3)))
    func editor_completionListClosesReliably() async throws {
        let (workspace, folder) = try await openSample()
        defer { try? FileManager.default.removeItem(at: folder) }
        let document = try #require(workspace.openFile(folder.appendingPathComponent("Lib1/Car.cs")))
        let (scroll, editor) = CodeTextView.make(document: document, workspace: workspace)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 900, height: 600), styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = scroll
        window.makeFirstResponder(editor)
        let anchor = (document.text as NSString).range(of: "    public string Name").location
        editor.setSelectedRange(NSRange(location: anchor, length: 0))
        editor.insertText("    \n\n\n", replacementRange: editor.selectedRange())
        func openList() async -> Bool {
            editor.setSelectedRange(NSRange(location: anchor + 4, length: 0))
            editor.insertText("p", replacementRange: editor.selectedRange())
            return await Samples.wait(30) { editor.completion.isVisible }
        }
        func undoTyping() {
            editor.dismissCompletion()
            editor.setSelectedRange(NSRange(location: anchor + 4, length: 1))
            editor.insertText("", replacementRange: editor.selectedRange())
        }
        let later = anchor + 7

        // 1. A late answer after the caret moved two lines down opens nothing.
        editor.setSelectedRange(NSRange(location: anchor + 4, length: 0))
        editor.insertText("p", replacementRange: editor.selectedRange())
        editor.setSelectedRange(NSRange(location: later, length: 0))
        try await Task.sleep(for: .seconds(3))
        #expect(!editor.completion.isVisible)
        undoTyping()

        // 2. Moving the caret behind the word closes the open list.
        #expect(await openList())
        editor.setSelectedRange(NSRange(location: later, length: 0))
        #expect(!editor.completion.isVisible)
        undoTyping()

        // 3. The editor leaving the window (another tab) closes the open list.
        #expect(await openList())
        scroll.removeFromSuperview()
        #expect(!editor.completion.isVisible)
        _ = await workspace.closeAll()
    }
}
