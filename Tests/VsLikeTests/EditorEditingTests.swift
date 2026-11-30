import AppKit
import Foundation
import Testing
@testable import VsLike

/// Editing commands of the real editor view on a plain text file (no analysis engine needed).
@MainActor
@Suite("Editor: block selection, moving lines, whole-line clipboard", .serialized)
struct EditorEditingTests {
    @MainActor
    final class Fixture {
        let workspace: Workspace
        let folder: URL
        let document: CodeDocument
        let editor: CodeTextView
        let window: NSWindow

        init(_ text: String) throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-editing-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            workspace = Workspace(preferences: Preferences(defaults: UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!))
            workspace.confirmSaveHandler = { _ in .discard }
            let url = folder.appendingPathComponent("notes.txt")
            try text.write(to: url, atomically: true, encoding: .utf8)
            document = try #require(workspace.openFile(url))
            let (scroll, editor) = CodeTextView.make(document: document, workspace: workspace)
            editor.clipboard = NSPasteboard(name: .init("vslike-tests-\(UUID().uuidString)"))
            self.editor = editor
            window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 700, height: 400), styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = scroll
            window.makeFirstResponder(editor)
        }

        isolated deinit {
            editor.clipboard.releaseGlobally()
            try? FileManager.default.removeItem(at: folder)
        }
    }

    // MARK: Block selection (#18)

    @Test func block_typingReplacesTheSelectionOnEveryLineAsOneUndoStep() throws {
        let f = try Fixture("let a = 1;\nlet b = 2;\nlet c = 3;\n")
        f.editor.selectBlock(from: (line: 0, column: 4), to: (line: 2, column: 5))
        #expect(f.editor.blockRanges?.count == 3)

        f.editor.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        f.editor.insertText("y", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(f.document.text == "let xy = 1;\nlet xy = 2;\nlet xy = 3;\n")
        #expect(f.editor.isBlockSelecting)

        f.document.undoManager.undo()
        f.document.undoManager.undo()
        #expect(f.document.text == "let a = 1;\nlet b = 2;\nlet c = 3;\n")
    }

    @Test func block_deleteBackwardOnCaretsRemovesOneCharacterPerLine() throws {
        let f = try Fixture("abc\nabc\nx\n")
        f.editor.selectBlock(from: (line: 0, column: 2), to: (line: 2, column: 2))

        f.editor.deleteBackward(nil)

        #expect(f.document.text == "ac\nac\n\n")
    }

    @Test func block_copyAndPasteDistributeLines() throws {
        let f = try Fixture("ab12\ncd34\n")
        f.editor.selectBlock(from: (line: 0, column: 2), to: (line: 1, column: 4))
        f.editor.copy(nil)
        #expect(f.editor.clipboard.string(forType: .string) == "12\n34")

        f.editor.selectBlock(from: (line: 0, column: 0), to: (line: 1, column: 0))
        f.editor.paste(nil)
        #expect(f.document.text == "12ab12\n34cd34\n")
    }

    @Test func block_enablesCopyAndCutInTheMenu() throws {
        let f = try Fixture("ab\ncd\n")
        f.editor.selectBlock(from: (line: 0, column: 0), to: (line: 1, column: 1))
        let copy = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        let cut = NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")

        #expect(f.editor.validateUserInterfaceItem(copy))
        #expect(f.editor.validateUserInterfaceItem(cut))
    }

    @Test func block_endsWithEscapeOrAClickAndKeepsTheCaret() throws {
        let f = try Fixture("abc\nabc\n")
        f.editor.selectBlock(from: (line: 0, column: 1), to: (line: 1, column: 1))
        f.editor.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(!f.editor.isBlockSelecting)

        f.editor.insertText("z", replacementRange: NSRange(location: NSNotFound, length: 0))
        #expect(f.document.text == "zabc\nabc\n")
    }

    @Test func block_mousePositionMapsToLineAndColumn() throws {
        let f = try Fixture("abcdef\nabcdef\n")
        let lm = try #require(f.editor.layoutManager)
        let container = try #require(f.editor.textContainer)
        lm.ensureLayout(for: container)
        let glyph = lm.glyphIndexForCharacter(at: 10)
        let line = lm.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        let x = line.minX + lm.location(forGlyphAt: glyph).x + f.editor.textContainerOrigin.x
        let point = NSPoint(x: x, y: line.midY + f.editor.textContainerOrigin.y)

        let position = f.editor.blockPosition(at: point)

        #expect(position.line == 1)
        #expect(position.column == 3)
        // Right of the line end the column keeps counting (lines shorter than the block get a caret at their end).
        #expect(f.editor.blockPosition(at: NSPoint(x: point.x + 200, y: point.y)).column > 6)
    }

    // MARK: Moving lines (#19)

    private func arrow(_ up: Bool, _ modifiers: NSEvent.ModifierFlags, in f: Fixture) throws -> NSEvent {
        let key = String(Character(UnicodeScalar(up ? NSUpArrowFunctionKey : NSDownArrowFunctionKey)!))
        return try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: modifiers.union([.function, .numericPad]), timestamp: 0,
            windowNumber: f.window.windowNumber, context: nil, characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: up ? 126 : 125
        ))
    }

    @Test func optionArrows_moveTheCaretLineAndUndoRestoresIt() throws {
        let f = try Fixture("one\ntwo\nthree\n")
        f.editor.setSelectedRange(NSRange(location: 5, length: 0))

        f.editor.keyDown(with: try arrow(true, .option, in: f))
        #expect(f.document.text == "two\none\nthree\n")
        #expect(f.editor.selectedRange() == NSRange(location: 1, length: 0))
        f.document.undoManager.undo()
        #expect(f.document.text == "one\ntwo\nthree\n")

        f.editor.setSelectedRange(NSRange(location: 5, length: 0))
        f.editor.keyDown(with: try arrow(false, .option, in: f))
        #expect(f.document.text == "one\nthree\ntwo\n")
        #expect(f.editor.selectedRange() == NSRange(location: 11, length: 0))
    }

    @Test func optionShiftArrow_stillExtendsTheSelection() throws {
        let f = try Fixture("one\ntwo\n")
        f.editor.setSelectedRange(NSRange(location: 5, length: 0))

        f.editor.keyDown(with: try arrow(true, [.option, .shift], in: f))

        #expect(f.document.text == "one\ntwo\n")
    }

    // MARK: Whole-line clipboard (#20)

    @Test func noSelection_copyTakesTheLineAndPasteInsertsItAbove() throws {
        let f = try Fixture("first\nsecond\n")
        f.editor.setSelectedRange(NSRange(location: 2, length: 0))
        let copy = NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        #expect(f.editor.validateUserInterfaceItem(copy))

        f.editor.copy(nil)
        #expect(f.editor.clipboard.string(forType: .string) == "first\n")

        f.editor.setSelectedRange(NSRange(location: 9, length: 0))
        f.editor.paste(nil)
        #expect(f.document.text == "first\nfirst\nsecond\n")
        #expect(f.editor.selectedRange() == NSRange(location: 15, length: 0))
    }

    @Test func noSelection_cutRemovesTheLineAndUndoBringsItBack() throws {
        let f = try Fixture("first\nsecond\nthird")
        f.editor.setSelectedRange(NSRange(location: 8, length: 0))

        f.editor.cut(nil)
        #expect(f.document.text == "first\nthird")
        #expect(f.editor.clipboard.string(forType: .string) == "second\n")
        #expect(f.editor.selectedRange() == NSRange(location: 6, length: 0))

        f.document.undoManager.undo()
        #expect(f.document.text == "first\nsecond\nthird")
    }
}
