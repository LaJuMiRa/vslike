import Foundation
import Testing
@testable import VsLikeKit

@Suite("Block (column) selection")
struct BlockSelectionTests {
    let text = "abcdef\nab\n\tx = 1;\nabcdefgh" as NSString
    var lineStarts: [Int] { [0, 7, 10, 18] }

    private func strings(_ ranges: [NSRange]) -> [String] {
        ranges.map { text.substring(with: $0) }
    }

    @Test func column_expandsTabsToTheNextStop() {
        #expect(BlockSelection.column(of: 3, in: text) == 3)
        #expect(BlockSelection.column(of: 11, in: text) == 4)
        #expect(BlockSelection.column(of: 12, in: text) == 5)
    }

    @Test func ranges_coverTheRectangleAndClipShortLines() {
        let ranges = BlockSelection.ranges(in: text, lineStarts: lineStarts, fromLine: 0, toLine: 3, columns: (2, 5))

        #expect(strings(ranges) == ["cde", "", "x", "cde"])
        #expect(ranges[1] == NSRange(location: 9, length: 0))
    }

    @Test func ranges_workWhenDraggedUpAndToTheLeft() {
        let ranges = BlockSelection.ranges(in: text, lineStarts: lineStarts, fromLine: 3, toLine: 0, columns: (5, 2))

        #expect(strings(ranges) == ["cde", "", "x", "cde"])
    }

    @Test func ranges_aVerticalLineGivesOneCaretPerLine() {
        let ranges = BlockSelection.ranges(in: text, lineStarts: lineStarts, fromLine: 0, toLine: 1, columns: (1, 1))

        #expect(ranges == [NSRange(location: 1, length: 0), NSRange(location: 8, length: 0)])
    }

    @Test func replace_typesIntoEveryLineAndPlacesTheCarets() {
        let ranges = [NSRange(location: 2, length: 3), NSRange(location: 9, length: 0), NSRange(location: 20, length: 3)]

        let result = BlockSelection.replace(ranges, with: ["X", "X", "X"])

        #expect(TextEditing.apply(result.edits, to: text as String) == "abXf\nabX\n\tx = 1;\nabXfgh")
        #expect(result.carets == [NSRange(location: 3, length: 0), NSRange(location: 8, length: 0), NSRange(location: 20, length: 0)])
    }

    @Test func deleteBackward_removesTheSelectedBlock() {
        let ranges = [NSRange(location: 2, length: 3), NSRange(location: 9, length: 0)]

        #expect(BlockSelection.backwardDeletion(of: ranges, in: text) == ranges)
    }

    @Test func deleteBackward_carets_removeOneCharacterButNeverTheLineBreak() {
        let carets = [NSRange(location: 2, length: 0), NSRange(location: 7, length: 0)]

        #expect(BlockSelection.backwardDeletion(of: carets, in: text) == [NSRange(location: 1, length: 1), NSRange(location: 7, length: 0)])
    }

    @Test func deleteForward_carets_stopAtTheLineEnd() {
        let carets = [NSRange(location: 2, length: 0), NSRange(location: 9, length: 0)]

        #expect(BlockSelection.forwardDeletion(of: carets, in: text) == [NSRange(location: 2, length: 1), NSRange(location: 9, length: 0)])
    }

    @Test func copy_joinsTheLines() {
        let ranges = BlockSelection.ranges(in: text, lineStarts: lineStarts, fromLine: 0, toLine: 1, columns: (0, 2))

        #expect(BlockSelection.text(of: ranges, in: text) == "ab\nab")
    }

    @Test func paste_distributesOneLinePerCaretWhenTheCountsMatch() {
        #expect(BlockSelection.pieces(of: "1\n2\n3", count: 3) == ["1", "2", "3"])
        #expect(BlockSelection.pieces(of: "1\n2\n3\n", count: 3) == ["1", "2", "3"])
        #expect(BlockSelection.pieces(of: "ab", count: 2) == ["ab", "ab"])
    }
}
