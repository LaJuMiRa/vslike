import Foundation
import Testing
@testable import VsLikeKit

@Suite("Line editing: moving lines, whole-line clipboard")
struct LineEditingTests {
    private func move(_ text: String, _ selection: NSRange, up: Bool) -> (text: String, selection: NSRange)? {
        guard let result = LineEditing.moveLines(in: text as NSString, selection: selection, up: up) else { return nil }
        return (TextEditing.apply([TextEdit(start: result.range.location, length: result.range.length, newText: result.text)], to: text), result.selection)
    }

    @Test func up_swapsWithThePreviousLineAndKeepsTheCaretColumn() throws {
        let result = try #require(move("a\nbb\ncc\n", NSRange(location: 4, length: 0), up: true))

        #expect(result.text == "bb\na\ncc\n")
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func down_swapsWithTheNextLine() throws {
        let result = try #require(move("a\nbb\ncc\n", NSRange(location: 3, length: 0), up: false))

        #expect(result.text == "a\ncc\nbb\n")
        #expect(result.selection == NSRange(location: 6, length: 0))
    }

    @Test func selection_movesAllTouchedLinesAndStaysSelected() throws {
        // "bb\ncc" selected, ending right after the line break of "cc" does not take the next line along.
        let result = try #require(move("a\nbb\ncc\ndd", NSRange(location: 2, length: 6), up: true))

        #expect(result.text == "bb\ncc\na\ndd")
        #expect(result.selection == NSRange(location: 0, length: 6))
    }

    @Test func lastLineWithoutLineBreak_movesUpAndTheBreaksStayInPlace() throws {
        let result = try #require(move("a\nb", NSRange(location: 3, length: 0), up: true))

        #expect(result.text == "b\na")
        #expect(result.selection == NSRange(location: 1, length: 0))
    }

    @Test func lineAboveTheLastLine_movesDownBehindIt() throws {
        let result = try #require(move("a\nb", NSRange(location: 0, length: 0), up: false))

        #expect(result.text == "b\na")
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func edges_changeNothing() {
        #expect(move("a\nb\n", NSRange(location: 0, length: 0), up: true) == nil)
        #expect(move("a\nb", NSRange(location: 2, length: 0), up: false) == nil)
        // The last line before the final line break does not move into the empty last line.
        #expect(move("a\nb\n", NSRange(location: 2, length: 0), up: false) == nil)
        #expect(move("a\n", NSRange(location: 2, length: 0), up: true) == nil)
    }

    // MARK: Whole-line clipboard

    @Test func wholeLine_copiesTheLineWithItsBreak() {
        let line = LineEditing.wholeLine(in: "a\nbb\ncc\n", at: 3)

        #expect(line.text == "bb\n")
        #expect(line.cutRange == NSRange(location: 2, length: 3))
    }

    @Test func wholeLine_lastLineWithoutBreak_getsOneAndCutTakesTheBreakBefore() {
        let line = LineEditing.wholeLine(in: "a\nbb", at: 4)

        #expect(line.text == "bb\n")
        #expect(line.cutRange == NSRange(location: 1, length: 3))
    }

    @Test func wholeLine_singleLineWithoutBreak() {
        let line = LineEditing.wholeLine(in: "abc", at: 1)

        #expect(line.text == "abc\n")
        #expect(line.cutRange == NSRange(location: 0, length: 3))
    }

    @Test func pasteLine_insertsAboveTheCaretLineAndKeepsTheCaretOnItsText() {
        let paste = LineEditing.lineInsertion(in: "a\nbb\n", at: 4, pasted: "x\n")

        #expect(paste.location == 2)
        #expect(paste.caret == 6)
        #expect(TextEditing.apply([TextEdit(start: paste.location, length: 0, newText: "x\n")], to: "a\nbb\n") == "a\nx\nbb\n")
    }
}

