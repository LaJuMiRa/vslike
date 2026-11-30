import Foundation
import Testing
@testable import VsLike

@MainActor
@Suite("Saving files automatically")
struct AutoSaveTests {
    private func makeWorkspace(autoSave: Bool) throws -> (Workspace, URL, CodeDocument) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-autosave-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let preferences = Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!)
        preferences.autoSave = autoSave
        let workspace = Workspace(preferences: preferences)
        workspace.autoSaveDelay = .milliseconds(50)
        let url = folder.appendingPathComponent("A.cs")
        try "class A {}".write(to: url, atomically: true, encoding: .utf8)
        let document = try #require(workspace.openFile(url))
        return (workspace, folder, document)
    }

    private func disk(_ document: CodeDocument) throws -> String {
        try String(contentsOf: document.url, encoding: .utf8)
    }

    @Test func enabled_savesShortlyAfterTheLastChange() async throws {
        let (workspace, folder, document) = try makeWorkspace(autoSave: true)
        defer { withExtendedLifetime(workspace) {}; try? FileManager.default.removeItem(at: folder) }

        document.replace(NSRange(location: 0, length: 0), with: "// x\n")
        #expect(try disk(document) == "class A {}")

        #expect(await Samples.wait(10) { (try? disk(document)) == "// x\nclass A {}" })
        #expect(!document.isDirty)
    }

    @Test func enabled_waitsUntilTypingPauses() async throws {
        let (workspace, folder, document) = try makeWorkspace(autoSave: true)
        defer { withExtendedLifetime(workspace) {}; try? FileManager.default.removeItem(at: folder) }

        // Changes 0.1 s apart with a 1 s delay: nothing is saved until the typing pauses.
        workspace.autoSaveDelay = .seconds(1)
        for _ in 0..<5 {
            document.replace(NSRange(location: 0, length: 0), with: "x")
            try await Task.sleep(for: .milliseconds(100))
        }
        #expect(try disk(document) == "class A {}")
        #expect(await Samples.wait(10) { (try? disk(document)) == "xxxxxclass A {}" })
    }

    @Test func enabled_closingATabSavesWithoutAsking() throws {
        let (workspace, folder, document) = try makeWorkspace(autoSave: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        var asked = false
        workspace.confirmSaveHandler = { _ in asked = true; return .cancel }

        document.replace(NSRange(location: 0, length: 0), with: "// x\n")
        #expect(workspace.close(.code(document)))

        #expect(!asked)
        #expect(try disk(document) == "// x\nclass A {}")
    }

    @Test func disabled_leavesTheFileUnsaved() async throws {
        let (workspace, folder, document) = try makeWorkspace(autoSave: false)
        defer { withExtendedLifetime(workspace) {}; try? FileManager.default.removeItem(at: folder) }

        document.replace(NSRange(location: 0, length: 0), with: "// x\n")
        try await Task.sleep(for: .milliseconds(300))

        #expect(try disk(document) == "class A {}")
        #expect(document.isDirty)
    }
}
