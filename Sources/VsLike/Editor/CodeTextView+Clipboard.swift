import AppKit
import VsLikeKit

/// Cut, copy and paste: a block selection acts on every line; without a selection ⌘X/⌘C take the whole caret line and
/// ⌘V puts such a line back in above the caret line (as in other code editors).
extension CodeTextView {
    /// Marks pasteboard text copied as a whole line, so that pasting it without a selection inserts a line.
    static let wholeLineType = NSPasteboard.PasteboardType("io.github.lajumira.vslike.whole-line")

    var hasEmptySelection: Bool { !isBlockSelecting && selectedRanges.count == 1 && selectedRange().length == 0 }

    /// NSTextView disables Copy and Cut (menu and ⌘C/⌘X) without a selected character; a block selection keeps the
    /// native selection empty, and without a selection they take the whole line.
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if isBlockSelecting || hasEmptySelection, item.action == #selector(copy(_:)) || item.action == #selector(cut(_:)) {
            return item.action == #selector(copy(_:)) || isEditable
        }
        return super.validateUserInterfaceItem(item)
    }

    override func copy(_ sender: Any?) {
        if isBlockSelecting {
            copyBlock()
        } else if hasEmptySelection {
            copyWholeLine()
        } else {
            super.copy(sender)
        }
    }

    override func cut(_ sender: Any?) {
        if isBlockSelecting {
            copyBlock()
            deleteInBlock(forward: false)
        } else if hasEmptySelection {
            let cutRange = copyWholeLine()
            replaceWholeLines(cutRange, with: "", caret: cutRange.location, actionName: String(localized: "Cut"))
        } else {
            super.cut(sender)
        }
    }

    override func paste(_ sender: Any?) {
        if isBlockSelecting {
            pasteIntoBlock()
        } else if hasEmptySelection, clipboard.availableType(from: [Self.wholeLineType]) != nil, let pasted = clipboard.string(forType: .string) {
            let insertion = LineEditing.lineInsertion(in: string as NSString, at: selectedRange().location, pasted: pasted)
            replaceWholeLines(NSRange(location: insertion.location, length: 0), with: pasted, caret: insertion.caret, actionName: String(localized: "Paste"))
        } else {
            super.paste(sender)
        }
    }

    /// Puts the caret line on the pasteboard and returns the range a cut removes.
    @discardableResult
    private func copyWholeLine() -> NSRange {
        let line = LineEditing.wholeLine(in: string as NSString, at: selectedRange().location)
        clipboard.declareTypes([.string, Self.wholeLineType], owner: nil)
        clipboard.setString(line.text, forType: .string)
        clipboard.setString("", forType: Self.wholeLineType)
        return line.cutRange
    }

    private func replaceWholeLines(_ range: NSRange, with text: String, caret: Int, actionName: String) {
        guard let textStorage, shouldChangeText(in: range, replacementString: text) else { return }
        dismissCompletion()
        snippet = nil
        textStorage.replaceCharacters(in: range, with: text)
        didChangeText()
        undoManager?.setActionName(actionName)
        setSelectedRange(NSRange(location: min(caret, (string as NSString).length), length: 0))
        scrollRangeToVisible(selectedRange())
    }
}
