import Foundation
import Testing
@testable import VsLike

@MainActor
@Suite("Editor tabs: reordering and closing")
struct TabOrderTests {
    private func makeWorkspace(files names: [String]) throws -> (Workspace, URL, [EditorTab]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-tabs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let preferences = Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!)
        let workspace = Workspace(preferences: preferences)
        workspace.confirmSaveHandler = { _ in .discard }
        for name in names {
            let url = folder.appendingPathComponent(name)
            try "// \(name)".write(to: url, atomically: true, encoding: .utf8)
            workspace.openFile(url)
        }
        return (workspace, folder, workspace.tabs)
    }

    private func titles(_ workspace: Workspace) -> [String] { workspace.tabs.map(\.title) }

    @Test func moveTab_beforeTargetReordersAndKeepsActiveTab() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let active = workspace.activeTabID

        workspace.moveTab(tabs[2].id, before: tabs[0].id)
        #expect(titles(workspace) == ["C.cs", "A.cs", "B.cs"])
        #expect(workspace.activeTabID == active)

        workspace.moveTab(tabs[0].id, before: nil)
        #expect(titles(workspace) == ["C.cs", "B.cs", "A.cs"])
    }

    @Test func moveTab_ontoItselfOrUnknownTabChangesNothing() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }

        workspace.moveTab(tabs[0].id, before: tabs[0].id)
        workspace.moveTab(UUID(), before: tabs[0].id)
        #expect(titles(workspace) == ["A.cs", "B.cs"])
    }

    @Test func closeTabs_toTheRightLeftAndAll() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs", "D.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }

        workspace.closeTabs(.right, of: tabs[1])
        #expect(titles(workspace) == ["A.cs", "B.cs"])

        workspace.closeTabs(.left, of: tabs[1])
        #expect(titles(workspace) == ["B.cs"])

        workspace.closeTabs(.all, of: tabs[1])
        #expect(workspace.tabs.isEmpty)
        #expect(workspace.activeTabID == nil)
    }

    @Test func closeTabs_cancelOnUnsavedTabStopsClosing() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        guard case let .code(document) = tabs[1] else { Issue.record("no code tab"); return }
        document.storage.replaceCharacters(in: NSRange(location: 0, length: 0), with: "x")
        document.textDidChange()
        #expect(document.isDirty)
        workspace.confirmSaveHandler = { _ in .cancel }

        workspace.closeTabs(.all, of: tabs[0])
        #expect(titles(workspace).contains("B.cs"))
    }
}
