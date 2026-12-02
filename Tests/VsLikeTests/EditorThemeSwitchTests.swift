import AppKit
import Foundation
import Testing
@testable import VsLike
import VsLikeKit

/// An open editor takes a newly chosen theme without reopening the file. The editor colours come from
/// `Preferences.shared`, so the test sets the shared theme and restores it afterwards.
@MainActor
@Suite("Editor: switching the theme", .serialized)
struct EditorThemeSwitchTests {
    @Test func openEditorTakesTheNewThemeColours() throws {
        let shared = Preferences.shared
        let previousID = shared.editorThemeID
        let previousCustom = shared.customTheme
        defer {
            shared.customTheme = previousCustom
            shared.editorThemeID = previousID
        }

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-theme-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let workspace = Workspace(preferences: Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!))
        let url = folder.appendingPathComponent("Greeter.cs")
        try "public class Greeter { }\n".write(to: url, atomically: true, encoding: .utf8)
        let document = try #require(workspace.openFile(url))
        let (_, editor) = CodeTextView.make(document: document, workspace: workspace)

        shared.editorThemeID = EditorTheme.dracula.id
        editor.applyTheme()
        #expect(srgb(editor.backgroundColor) == EditorTheme.dracula[.background])
        #expect(srgb(editor.insertionPointColor) == EditorTheme.dracula[.cursor])
        #expect(srgb(keywordColor(in: editor)) == EditorTheme.dracula[.keyword])

        shared.setColor(try #require(ThemeColor(hex: "#123456")), for: .keyword)
        editor.applyTheme()
        #expect(srgb(keywordColor(in: editor)) == ThemeColor(hex: "#123456"))
        #expect(srgb(editor.backgroundColor) == EditorTheme.dracula[.background])
    }

    /// Colour of `public` at the start of the text.
    private func keywordColor(in editor: CodeTextView) -> NSColor? {
        editor.layoutManager?.temporaryAttribute(.foregroundColor, atCharacterIndex: 0, effectiveRange: nil) as? NSColor
    }

    private func srgb(_ color: NSColor?) -> ThemeColor? {
        color?.usingColorSpace(.sRGB).flatMap(ThemeColor.init)
    }
}
