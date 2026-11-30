import Foundation

/// Block (column) selection: one range per line inside a rectangle of visual columns. Ranges are UTF-16, sorted by
/// line and never contain a line break; an empty range is a caret on that line.
public enum BlockSelection {
    /// Visual column of an offset in its line; a tab advances to the next multiple of `tabWidth`.
    public static func column(of offset: Int, in text: NSString, tabWidth: Int = 4) -> Int {
        let lineStart = text.lineRange(for: NSRange(location: min(offset, text.length), length: 0)).location
        var column = 0
        for index in lineStart..<min(offset, text.length) {
            column = advance(column, over: text.character(at: index), tabWidth: tabWidth)
        }
        return column
    }

    /// The ranges of the rectangle between two lines (0-based, either order) and two visual columns (either order).
    /// Lines shorter than the rectangle get a caret at their end.
    public static func ranges(in text: NSString, lineStarts: [Int], fromLine: Int, toLine: Int, columns: (Int, Int), tabWidth: Int = 4) -> [NSRange] {
        guard !lineStarts.isEmpty else { return [] }
        let first = max(0, min(fromLine, toLine))
        let last = min(lineStarts.count - 1, max(fromLine, toLine))
        let left = min(columns.0, columns.1)
        let right = max(columns.0, columns.1)
        guard first <= last else { return [] }
        return (first...last).map { line in
            let start = lineStarts[line]
            let end = line + 1 < lineStarts.count ? lineStarts[line + 1] - 1 : text.length
            let from = offset(forColumn: left, from: start, to: end, in: text, tabWidth: tabWidth)
            let to = offset(forColumn: right, from: start, to: end, in: text, tabWidth: tabWidth)
            return NSRange(location: from, length: to - from)
        }
    }

    /// Edits that replace every range with its text, and the carets behind the inserted texts afterwards.
    public static func replace(_ ranges: [NSRange], with texts: [String]) -> (edits: [TextEdit], carets: [NSRange]) {
        var shift = 0
        var edits: [TextEdit] = []
        var carets: [NSRange] = []
        for (range, newText) in zip(ranges, texts) {
            let length = (newText as NSString).length
            edits.append(TextEdit(start: range.location, length: range.length, newText: newText))
            carets.append(NSRange(location: range.location + shift + length, length: 0))
            shift += length - range.length
        }
        return (edits, carets)
    }

    /// What ⌫ removes: the selected block, or else the character before each caret (not across the line start).
    public static func backwardDeletion(of ranges: [NSRange], in text: NSString) -> [NSRange] {
        if ranges.contains(where: { $0.length > 0 }) { return ranges }
        return ranges.map { caret in
            let lineStart = text.lineRange(for: NSRange(location: caret.location, length: 0)).location
            guard caret.location > lineStart else { return caret }
            return text.rangeOfComposedCharacterSequence(at: caret.location - 1)
        }
    }

    /// What ⌦ removes: the selected block, or else the character after each caret (not the line break).
    public static func forwardDeletion(of ranges: [NSRange], in text: NSString) -> [NSRange] {
        if ranges.contains(where: { $0.length > 0 }) { return ranges }
        return ranges.map { caret in
            guard caret.location < text.length, text.character(at: caret.location) != 10 else { return caret }
            return text.rangeOfComposedCharacterSequence(at: caret.location)
        }
    }

    /// The copied text: the lines of the block joined by line breaks.
    public static func text(of ranges: [NSRange], in text: NSString) -> String {
        ranges.map { text.substring(with: $0) }.joined(separator: "\n")
    }

    /// Pasted text for `count` lines: one line each when the line counts match (a trailing line break is ignored),
    /// otherwise the whole text on every line.
    public static func pieces(of pasted: String, count: Int) -> [String] {
        var lines = pasted.components(separatedBy: "\n")
        if lines.count > 1, lines.last == "" { lines.removeLast() }
        return lines.count == count ? lines : Array(repeating: pasted, count: count)
    }

    /// First offset in `start..<end` at or right of `column` (a column inside a tab snaps behind the tab), or `end`.
    private static func offset(forColumn column: Int, from start: Int, to end: Int, in text: NSString, tabWidth: Int) -> Int {
        var current = 0
        var index = start
        while index < end && current < column {
            current = advance(current, over: text.character(at: index), tabWidth: tabWidth)
            index += 1
        }
        return index
    }

    private static func advance(_ column: Int, over character: unichar, tabWidth: Int) -> Int {
        character == 9 ? (column / tabWidth + 1) * tabWidth : column + 1
    }
}
