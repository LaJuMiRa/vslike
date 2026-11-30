import Foundation

/// Editing whole lines: moving them up and down, copy, cut and paste without a selection. Offsets are UTF-16, line
/// breaks are "\n".
public enum LineEditing {
    /// Swaps the lines touched by `selection` with the line above (`up`) or below. Returns the replaced range, its new
    /// text and the moved selection, or nil at the start or end of the text. A selection ending right after a line
    /// break does not include the next line; the empty line after a final line break is never swapped.
    public static func moveLines(in text: NSString, selection: NSRange, up: Bool) -> (range: NSRange, text: String, selection: NSRange)? {
        var probe = selection
        if probe.length > 0, text.character(at: NSMaxRange(probe) - 1) == 10 {
            probe.length -= 1
        }
        let block = text.lineRange(for: probe)
        guard block.length > 0 else { return nil }
        let blockEndsWithBreak = text.character(at: NSMaxRange(block) - 1) == 10
        let other: NSRange
        if up {
            guard block.location > 0 else { return nil }
            other = text.lineRange(for: NSRange(location: block.location - 1, length: 0))
        } else {
            guard blockEndsWithBreak, NSMaxRange(block) < text.length else { return nil }
            other = text.lineRange(for: NSRange(location: NSMaxRange(block), length: 0))
        }
        let combined = NSUnionRange(block, other)
        let endsWithBreak = text.character(at: NSMaxRange(combined) - 1) == 10
        let blockBody = body(of: block, in: text)
        let otherBody = body(of: other, in: text)
        let newText = (up ? [blockBody, otherBody] : [otherBody, blockBody]).joined(separator: "\n") + (endsWithBreak ? "\n" : "")
        let blockStart = up ? combined.location : combined.location + (otherBody as NSString).length + 1
        return (combined, newText, NSRange(location: blockStart + selection.location - block.location, length: selection.length))
    }

    /// The text of whole lines without the final line break.
    private static func body(of lines: NSRange, in text: NSString) -> String {
        let hasBreak = lines.length > 0 && text.character(at: NSMaxRange(lines) - 1) == 10
        return text.substring(with: NSRange(location: lines.location, length: lines.length - (hasBreak ? 1 : 0)))
    }
}

extension LineEditing {
    /// Copy or cut without a selection: the caret line including its line break (one is added to a last line
    /// without), and the range a cut removes (for a last line without break, the break before it).
    public static func wholeLine(in text: NSString, at caret: Int) -> (text: String, cutRange: NSRange) {
        let line = text.lineRange(for: NSRange(location: min(caret, text.length), length: 0))
        let hasBreak = line.length > 0 && text.character(at: NSMaxRange(line) - 1) == 10
        let copied = text.substring(with: line) + (hasBreak ? "" : "\n")
        if hasBreak || line.location == 0 {
            return (copied, line)
        }
        return (copied, NSRange(location: line.location - 1, length: line.length + 1))
    }

    /// Paste of a copied whole line without a selection: it goes in above the caret line, and the caret stays on the
    /// same text (moved down by the pasted text).
    public static func lineInsertion(in text: NSString, at caret: Int, pasted: String) -> (location: Int, caret: Int) {
        let lineStart = text.lineRange(for: NSRange(location: min(caret, text.length), length: 0)).location
        return (lineStart, caret + (pasted as NSString).length)
    }
}
