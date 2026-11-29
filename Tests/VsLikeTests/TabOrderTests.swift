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

@MainActor
@Suite("Split editor: two panes")
struct SplitEditorTests {
    private func makeWorkspace(files names: [String]) throws -> (Workspace, URL, [EditorTab]) {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-split-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let workspace = Workspace(preferences: Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!))
        workspace.confirmSaveHandler = { _ in .discard }
        for name in names {
            let url = folder.appendingPathComponent(name)
            try "// \(name)".write(to: url, atomically: true, encoding: .utf8)
            workspace.openFile(url)
        }
        return (workspace, folder, workspace.tabs)
    }

    @Test func openToSide_showsTabRightAndKeepsAnotherTabLeft() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }

        workspace.openToSide(tabs[0])
        #expect(workspace.isSplit)
        #expect(workspace.secondaryTabID == tabs[0].id)
        #expect(workspace.primaryTabID != tabs[0].id)
        #expect(workspace.primaryTabID != nil)
        #expect(workspace.activeTabID == tabs[0].id)
        #expect(workspace.isSecondaryFocused)
    }

    @Test func openToSide_needsAtLeastTwoTabs() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }

        workspace.openToSide(tabs[0])
        #expect(!workspace.isSplit)
    }

    @Test func activeTabID_inFocusedPaneReplacesOnlyThatPane() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.openToSide(tabs[2])
        let left = workspace.primaryTabID

        let other = tabs.first { $0.id != left && $0.id != tabs[2].id }!
        workspace.activeTabID = other.id
        #expect(workspace.secondaryTabID == other.id)
        #expect(workspace.primaryTabID == left)

        // Selecting the tab of the other pane focuses it instead of showing the file twice.
        workspace.activeTabID = left
        #expect(!workspace.isSecondaryFocused)
        #expect(workspace.primaryTabID == left)
        #expect(workspace.secondaryTabID == other.id)
    }

    @Test func closingTheRightTab_endsTheSplit() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.openToSide(tabs[2])

        workspace.close(tabs[2])
        #expect(!workspace.isSplit)
        #expect(!workspace.isSecondaryFocused)
        #expect(workspace.activeTabID == workspace.primaryTabID)
        #expect(workspace.primaryTabID != nil)
    }

    @Test func closingTheLeftTab_picksAnotherTabNotShownOnTheRight() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.openToSide(tabs[2])
        let left = try #require(tabs.first { $0.id == workspace.primaryTabID })

        workspace.close(left)
        #expect(workspace.isSplit)
        #expect(workspace.primaryTabID != workspace.secondaryTabID)
        #expect(workspace.tabs.contains { $0.id == workspace.primaryTabID })
    }

    @Test func closingTheLastLeftCandidate_promotesTheRightTab() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.openToSide(tabs[1])
        let left = try #require(tabs.first { $0.id == workspace.primaryTabID })

        workspace.close(left)
        #expect(!workspace.isSplit)
        #expect(workspace.primaryTabID == tabs[1].id)
        #expect(workspace.activeTabID == tabs[1].id)
    }

    @Test func closeSplit_keepsAllTabsOpen() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.openToSide(tabs[1])

        workspace.closeSplit()
        #expect(!workspace.isSplit)
        #expect(workspace.tabs.count == 2)
        #expect(workspace.activeTabID == workspace.primaryTabID)
    }

    @Test func openFile_toSide_opensANewFileNextToTheCurrentOne() throws {
        let (workspace, folder, _) = try makeWorkspace(files: ["A.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let b = folder.appendingPathComponent("B.cs")
        try "// B".write(to: b, atomically: true, encoding: .utf8)

        let document = try #require(workspace.openFile(b, toSide: true))
        #expect(workspace.isSplit)
        #expect(workspace.secondaryTabID == document.id)
        #expect(workspace.tabs.count == 2)
    }

    @Test func closingAllTabs_clearsBothPanes() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.openToSide(tabs[1])

        workspace.closeTabs(.all, of: tabs[0])
        #expect(workspace.tabs.isEmpty)
        #expect(workspace.primaryTabID == nil && workspace.secondaryTabID == nil)
        #expect(workspace.activeTabID == nil)
    }

    @Test func place_trailingAndLeadingOnASinglePane() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        let current = try #require(workspace.activeTabID)
        let dragged = try #require(tabs.first { $0.id != current })

        workspace.place(dragged, at: .leading)
        #expect(workspace.primaryTabID == dragged.id)
        #expect(workspace.secondaryTabID == current)
        #expect(!workspace.isSecondaryFocused)

        workspace.closeSplit()
        workspace.place(dragged, at: .trailing)
        #expect(workspace.secondaryTabID == dragged.id)
        #expect(workspace.primaryTabID != dragged.id)
        #expect(workspace.isSecondaryFocused)
    }

    @Test func place_inASplitSwapsOrReplacesPanes() throws {
        let (workspace, folder, tabs) = try makeWorkspace(files: ["A.cs", "B.cs", "C.cs"])
        defer { try? FileManager.default.removeItem(at: folder) }
        workspace.place(tabs[2], at: .trailing)
        let left = try #require(workspace.primaryTabID)

        // The right tab dropped on the left edge swaps the panes: never the same tab twice.
        workspace.place(tabs[2], at: .leading)
        #expect(workspace.primaryTabID == tabs[2].id)
        #expect(workspace.secondaryTabID == left)

        // A third tab dropped on the right edge replaces the right pane only.
        let third = try #require(tabs.first { $0.id != tabs[2].id && $0.id != left })
        workspace.place(third, at: .trailing)
        #expect(workspace.primaryTabID == tabs[2].id)
        #expect(workspace.secondaryTabID == third.id)

        // The left tab dropped on the right edge swaps back.
        workspace.place(tabs[2], at: .trailing)
        #expect(workspace.primaryTabID == third.id)
        #expect(workspace.secondaryTabID == tabs[2].id)
    }
}
