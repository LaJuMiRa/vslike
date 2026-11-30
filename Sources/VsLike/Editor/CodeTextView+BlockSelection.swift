import AppKit
import VsLikeKit

/// Block (column) selection: ⌥⇧-drag (or ⌥-drag) selects a rectangle, one range per line. Typing, ⌫/⌦, Tab, copy,
/// cut and paste act on every line; Escape, a click or any caret movement returns to the normal selection.
/// NSTextView's own rectangular selection only edits the first range, hence this model on top of it.
extension CodeTextView {
    var isBlockSelecting: Bool { blockRanges != nil }

    // MARK: Mouse

    func trackBlockSelection(from event: NSEvent) {
        guard let window else { return }
        window.makeFirstResponder(self)
        dismissCompletion()
        dismissSignatureHelp()
        snippet = nil
        let anchor = blockPosition(at: convert(event.locationInWindow, from: nil))
        selectBlock(from: anchor, to: anchor)
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            if next.type == .leftMouseUp { break }
            autoscroll(with: next)
            selectBlock(from: anchor, to: blockPosition(at: convert(next.locationInWindow, from: nil)))
        }
        // A block on a single line is an ordinary selection.
        if let ranges = blockRanges, ranges.count == 1 {
            setSelectedRange(ranges[0])
        }
    }

    func selectBlock(from anchor: (line: Int, column: Int), to head: (line: Int, column: Int)) {
        let ranges = BlockSelection.ranges(in: string as NSString, lineStarts: lineStarts, fromLine: anchor.line, toLine: head.line, columns: (anchor.column, head.column))
        let headIndex = head.line >= anchor.line ? ranges.count - 1 : 0
        setBlockRanges(ranges, caret: ranges.isEmpty ? nil : NSMaxRange(ranges[headIndex]))
    }

    /// Line (0-based) and visual column under a point; columns continue past the end of a line.
    func blockPosition(at point: NSPoint) -> (line: Int, column: Int) {
        guard let layoutManager, let textContainer, let font else { return (0, 0) }
        let origin = textContainerOrigin
        let local = NSPoint(x: point.x - origin.x, y: point.y - origin.y)
        let line: Int
        let extra = layoutManager.extraLineFragmentRect
        if extra.height > 0, local.y >= extra.minY {
            line = lineCount - 1
        } else {
            let glyph = layoutManager.glyphIndex(for: local, in: textContainer)
            line = lineNumber(at: layoutManager.characterIndexForGlyph(at: glyph)) - 1
        }
        let space = (" " as NSString).size(withAttributes: [.font: font]).width
        let column = Int(((local.x - textContainer.lineFragmentPadding) / max(1, space)).rounded())
        return (line, max(0, column))
    }

    // MARK: State

    /// Shows a block; the native caret sits at `caret` (kept for scrolling and as the place to continue from).
    func setBlockRanges(_ ranges: [NSRange], caret: Int?) {
        isSettingBlockSelection = true
        blockRanges = ranges
        if let caret {
            setSelectedRange(NSRange(location: caret, length: 0))
        }
        isSettingBlockSelection = false
        needsDisplay = true
    }

    /// Leaves block mode; the native caret stays where it is.
    func endBlockSelection() {
        guard blockRanges != nil else { return }
        blockRanges = nil
        needsDisplay = true
    }

    // MARK: Editing

    func replaceBlock(with texts: [String], ranges: [NSRange]) {
        guard let textStorage, ranges.count == texts.count else { return }
        let result = BlockSelection.replace(ranges, with: texts)
        isSettingBlockSelection = true
        undoManager?.beginUndoGrouping()
        for edit in result.edits.reversed() where edit.length > 0 || !edit.newText.isEmpty {
            let range = NSRange(location: edit.start, length: edit.length)
            if shouldChangeText(in: range, replacementString: edit.newText) {
                textStorage.replaceCharacters(in: range, with: edit.newText)
                didChangeText()
            }
        }
        undoManager?.endUndoGrouping()
        isSettingBlockSelection = false
        setBlockRanges(result.carets, caret: result.carets.last.map(\.location))
    }

    func insertIntoBlock(_ text: String) {
        guard let ranges = blockRanges else { return }
        replaceBlock(with: Array(repeating: text, count: ranges.count), ranges: ranges)
    }

    func deleteInBlock(forward: Bool) {
        guard let ranges = blockRanges else { return }
        let text = string as NSString
        let doomed = forward ? BlockSelection.forwardDeletion(of: ranges, in: text) : BlockSelection.backwardDeletion(of: ranges, in: text)
        replaceBlock(with: Array(repeating: "", count: doomed.count), ranges: doomed)
    }

    func copyBlock() {
        guard let ranges = blockRanges else { return }
        clipboard.clearContents()
        clipboard.setString(BlockSelection.text(of: ranges, in: string as NSString), forType: .string)
    }

    func pasteIntoBlock() {
        guard let ranges = blockRanges, let pasted = clipboard.string(forType: .string) else { return }
        replaceBlock(with: BlockSelection.pieces(of: pasted.replacingOccurrences(of: "\r\n", with: "\n"), count: ranges.count), ranges: ranges)
    }

    override func deleteForward(_ sender: Any?) {
        if isBlockSelecting {
            deleteInBlock(forward: true)
            return
        }
        super.deleteForward(sender)
    }

    // MARK: Drawing

    /// Fills the selected part of every line of the block (drawn under the text).
    func drawBlockSelection() {
        guard let ranges = blockRanges, let layoutManager, let textContainer else { return }
        let length = (string as NSString).length
        Palette.selection.setFill()
        for range in ranges where range.length > 0 && NSMaxRange(range) <= length {
            let glyphs = layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil)
            let rect = layoutManager.boundingRect(forGlyphRange: glyphs, in: textContainer)
            rect.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y).fill()
        }
    }

    /// One caret per line of the block (drawn over the text, not blinking).
    func drawBlockCarets() {
        guard let ranges = blockRanges, window?.firstResponder === self else { return }
        insertionPointColor.setFill()
        for range in ranges {
            if let rect = caretRect(at: NSMaxRange(range)) {
                NSRect(x: rect.minX, y: rect.minY, width: 1.5, height: rect.height).fill()
            }
        }
    }

    private func caretRect(at offset: Int) -> NSRect? {
        guard let layoutManager, let textContainer else { return nil }
        let length = (string as NSString).length
        guard offset <= length else { return nil }
        let origin = textContainerOrigin
        if offset == length, layoutManager.extraLineFragmentRect.height > 0 {
            let extra = layoutManager.extraLineFragmentRect
            return NSRect(x: origin.x + extra.minX + textContainer.lineFragmentPadding, y: origin.y + extra.minY, width: 0, height: extra.height)
        }
        let glyph: Int
        var x: CGFloat
        if offset == length {
            guard length > 0 else { return nil }
            glyph = layoutManager.glyphIndexForCharacter(at: length - 1)
            let last = layoutManager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: textContainer)
            x = last.maxX
        } else {
            glyph = layoutManager.glyphIndexForCharacter(at: offset)
            x = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minX + layoutManager.location(forGlyphAt: glyph).x
        }
        let line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        x += origin.x
        return NSRect(x: x, y: origin.y + line.minY, width: 0, height: line.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawBlockCarets()
    }

    override func drawInsertionPoint(in rect: NSRect, color: NSColor, turnedOn flag: Bool) {
        // The block draws its own carets; the native one would blink on top of one of them.
        guard !isBlockSelecting else { return }
        super.drawInsertionPoint(in: rect, color: color, turnedOn: flag)
    }
}
