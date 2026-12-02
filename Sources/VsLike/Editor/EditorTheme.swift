import AppKit
import SwiftUI
import VsLikeKit

/// Colours of VsLike's own look: slate surfaces with an amber accent (the app icon's colours). Every colour adapts to
/// light and dark appearance; the editor's colours come from the chosen editor theme.
enum Palette {
    static let accent = NSColor(name: "accent") { $0.isDark ? NSColor(srgbRed: 0.95, green: 0.70, blue: 0.29, alpha: 1) : NSColor(srgbRed: 0.80, green: 0.52, blue: 0.08, alpha: 1) }
    // Editor surfaces come from the chosen editor theme (Settings › Themes).
    @MainActor static var editorBackground: NSColor { Preferences.shared.editorColors[.background] }
    @MainActor static var cursor: NSColor { Preferences.shared.editorColors[.cursor] }
    @MainActor static var gutterText: NSColor { Preferences.shared.editorColors[.lineNumber] }
    @MainActor static var gutterActive: NSColor { Preferences.shared.editorColors[.activeLineNumber] }
    @MainActor static var currentLine: NSColor { Preferences.shared.editorColors[.currentLine] }
    @MainActor static var selection: NSColor { Preferences.shared.editorColors[.selection] }
    @MainActor static var bracketMatch: NSColor { Preferences.shared.editorColors[.bracketMatch] }
    static let executionLine = NSColor(name: "executionLine") { $0.isDark ? NSColor(srgbRed: 0.95, green: 0.78, blue: 0.2, alpha: 0.18) : NSColor(srgbRed: 1, green: 0.85, blue: 0.2, alpha: 0.35) }
    static let breakpoint = NSColor(srgbRed: 0.90, green: 0.30, blue: 0.27, alpha: 1)
    static let error = NSColor(srgbRed: 0.93, green: 0.33, blue: 0.31, alpha: 1)
    static let warning = NSColor(srgbRed: 0.93, green: 0.68, blue: 0.20, alpha: 1)
    static let info = NSColor(srgbRed: 0.36, green: 0.62, blue: 0.95, alpha: 1)
    static let styleCop = NSColor(srgbRed: 0.33, green: 0.72, blue: 0.68, alpha: 1)
    static let success = NSColor(srgbRed: 0.30, green: 0.74, blue: 0.45, alpha: 1)

    static func color(for severity: DiagnosticSeverity) -> NSColor {
        switch severity {
        case .error: return error
        case .warning: return warning
        case .info, .hidden: return info
        }
    }
}

extension NSAppearance {
    var isDark: Bool { bestMatch(from: [.darkAqua, .aqua]) == .darkAqua }
}

extension NSColor {
    convenience init(name: String, dynamic: @escaping @Sendable (NSAppearance) -> NSColor) {
        self.init(name: NSColor.Name(name), dynamicProvider: dynamic)
    }
}

extension Color {
    static let vsAccent = Color(nsColor: Palette.accent)
    static let vsError = Color(nsColor: Palette.error)
    static let vsWarning = Color(nsColor: Palette.warning)
    static let vsInfo = Color(nsColor: Palette.info)
    static let vsStyleCop = Color(nsColor: Palette.styleCop)
    static let vsSuccess = Color(nsColor: Palette.success)

    static func severity(_ severity: DiagnosticSeverity) -> Color { Color(nsColor: Palette.color(for: severity)) }
}

/// Colours of an editor theme as AppKit colours. A theme that differs between light and dark appearance (VsLike's own)
/// gets dynamic colours; any other theme sets the app's appearance itself and gets fixed colours.
struct EditorColors {
    private let colors: [EditorTheme.Role: NSColor]

    init(_ variants: (light: EditorTheme, dark: EditorTheme)) {
        var colors: [EditorTheme.Role: NSColor] = [:]
        for role in EditorTheme.Role.allCases {
            let light = NSColor(variants.light[role])
            let dark = NSColor(variants.dark[role])
            colors[role] = variants.light[role] == variants.dark[role] ? dark : NSColor(name: nil) { $0.isDark ? dark : light }
        }
        self.colors = colors
    }

    subscript(role: EditorTheme.Role) -> NSColor { colors[role] ?? .textColor }
}

extension NSColor {
    convenience init(_ color: ThemeColor) {
        self.init(srgbRed: CGFloat(color.red) / 255, green: CGFloat(color.green) / 255, blue: CGFloat(color.blue) / 255, alpha: CGFloat(color.alpha) / 255)
    }
}

extension EditorTheme {
    /// Name of the user's own theme in the interface.
    static var customName: String { String(localized: "Custom") }
}

/// Syntax colours for lexical tokens and Roslyn's semantic classifications, from the chosen editor theme.
@MainActor
enum SyntaxColors {
    private static func color(_ role: EditorTheme.Role) -> NSColor { Preferences.shared.editorColors[role] }

    static var text: NSColor { color(.text) }
    static var keyword: NSColor { color(.keyword) }
    static var type: NSColor { color(.type) }
    static var interface: NSColor { color(.interface) }
    static var method: NSColor { color(.method) }
    static var member: NSColor { color(.member) }
    static var local: NSColor { color(.local) }
    static var parameter: NSColor { color(.parameter) }
    static var string: NSColor { color(.string) }
    static var number: NSColor { color(.number) }
    static var comment: NSColor { color(.comment) }
    static var preprocessor: NSColor { color(.preprocessor) }
    static var namespace: NSColor { color(.namespace) }
    static var punctuation: NSColor { color(.punctuation) }

    static func color(for kind: TokenKind) -> NSColor {
        switch kind {
        case .keyword, .controlKeyword, .typeKeyword: return keyword
        case .identifier: return text
        case .number: return number
        case .string, .character: return string
        case .comment, .docComment: return comment
        case .preprocessor: return preprocessor
        case .operator, .punctuation: return punctuation
        }
    }

    /// Colour for a Roslyn classification name (see SemanticClassifications in the engine), nil keeps the lexical one.
    static func color(forClassification name: String) -> NSColor? {
        switch name {
        case "class", "struct", "enum", "delegate", "record", "typeParameter": return type
        case "interface": return interface
        case "method", "extensionMethod": return method
        case "property", "field", "event", "constant", "enumMember": return member
        case "parameter": return parameter
        case "local": return local
        case "namespace": return namespace
        case "keyword": return keyword
        default: return nil
        }
    }
}

extension NSColor {
    convenience init(hex: UInt32, alpha: CGFloat = 1) {
        self.init(
            srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: alpha
        )
    }
}
