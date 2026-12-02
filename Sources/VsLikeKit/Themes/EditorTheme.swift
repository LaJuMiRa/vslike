import Foundation

/// An sRGB colour with alpha, written as `#RRGGBB` or `#RRGGBBAA` in JSON.
public struct ThemeColor: Codable, Hashable, Sendable {
    public var red: UInt8
    public var green: UInt8
    public var blue: UInt8
    public var alpha: UInt8

    public init(red: UInt8, green: UInt8, blue: UInt8, alpha: UInt8 = 255) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    /// `#RRGGBB` or `#RRGGBBAA` (the `#` is optional); nil for anything else.
    public init?(hex: String) {
        let digits = hex.hasPrefix("#") ? hex.dropFirst() : Substring(hex)
        guard digits.count == 6 || digits.count == 8, let value = UInt32(digits, radix: 16) else { return nil }
        let rgba = digits.count == 6 ? value << 8 | 0xFF : value
        self.init(red: UInt8(rgba >> 24 & 0xFF), green: UInt8(rgba >> 16 & 0xFF), blue: UInt8(rgba >> 8 & 0xFF), alpha: UInt8(rgba & 0xFF))
    }

    public var hex: String {
        let rgb = String(format: "#%02X%02X%02X", red, green, blue)
        return alpha == 255 ? rgb : rgb + String(format: "%02X", alpha)
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let color = ThemeColor(hex: text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a #RRGGBB or #RRGGBBAA colour: \(text)")
        }
        self = color
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hex)
    }
}

/// Colours of the code editor: surfaces, line numbers and syntax. A theme is either light or dark; VsLike's own theme
/// is the pair `vslikeLight`/`vslikeDark` and follows the system appearance.
public struct EditorTheme: Codable, Hashable, Sendable, Identifiable {
    public enum Role: String, Codable, CaseIterable, CodingKeyRepresentable, Sendable {
        case background, text, cursor, selection, currentLine, lineNumber, activeLineNumber, bracketMatch
        case keyword, type, interface, method, member, local, parameter, string, number, comment, preprocessor, namespace, punctuation
    }

    public var id: String
    public var name: String
    public var isDark: Bool
    public var colors: [Role: ThemeColor]

    public init(id: String, name: String, isDark: Bool, colors: [Role: ThemeColor]) {
        self.id = id
        self.name = name
        self.isDark = isDark
        self.colors = colors
    }

    /// The colour of a role; a role the theme does not define (an older or hand-edited custom theme) takes the colour
    /// of VsLike's theme with the same brightness.
    public subscript(role: Role) -> ThemeColor {
        get {
            if let color = colors[role] {
                return color
            }
            let fallback = isDark ? Self.vslikeDark : Self.vslikeLight
            return fallback.colors[role] ?? ThemeColor(red: 128, green: 128, blue: 128)
        }
        set { colors[role] = newValue }
    }

    /// A copy under another id and name, e.g. a built-in theme as the start of the custom theme.
    public func renamed(id: String, name: String) -> EditorTheme {
        EditorTheme(id: id, name: name, isDark: isDark, colors: Dictionary(uniqueKeysWithValues: Role.allCases.map { ($0, self[$0]) }))
    }
}

// MARK: Choice

extension EditorTheme {
    /// Id of the automatic VsLike theme (light or dark with the system appearance).
    public static let automaticID = "vslike"
    /// Id of the user's own theme.
    public static let customID = "custom"

    /// The themes offered in the settings besides "VsLike" and "Custom".
    public static let presets: [EditorTheme] = [dracula, monokai, oneDark, nord, solarizedLight]

    public static func preset(id: String) -> EditorTheme? {
        ([vslikeDark, vslikeLight] + presets).first { $0.id == id }
    }

    /// The light and dark variant of the theme chosen by `id`: the same theme twice unless the theme is the automatic one.
    /// An unknown id (a theme removed in a later version) falls back to the automatic theme.
    public static func variants(forID id: String, custom: EditorTheme) -> (light: EditorTheme, dark: EditorTheme) {
        if id == customID {
            return (custom, custom)
        }
        if let theme = preset(id: id) {
            return (theme, theme)
        }
        return (vslikeLight, vslikeDark)
    }
}

// MARK: Built-in themes

extension EditorTheme {
    private static func make(_ id: String, _ name: String, dark: Bool, _ hex: [Role: String]) -> EditorTheme {
        EditorTheme(id: id, name: name, isDark: dark, colors: hex.compactMapValues(ThemeColor.init(hex:)))
    }

    public static let vslikeDark = make("vslike-dark", "VsLike Dark", dark: true, [
        .background: "#1B1D22", .text: "#DCDFE6", .cursor: "#F2B34A", .selection: "#F2B34A38", .currentLine: "#FFFFFF0B",
        .lineNumber: "#FFFFFF47", .activeLineNumber: "#FFFFFFBF", .bracketMatch: "#FFFFFF24",
        .keyword: "#FF8FB1", .type: "#6CD4C4", .interface: "#9BE7C4", .method: "#82B8FF", .member: "#C0AEFF",
        .local: "#E8EAF0", .parameter: "#F2D7A6", .string: "#F2C97D", .number: "#9BE2A0", .comment: "#6F7787",
        .preprocessor: "#E8A06C", .namespace: "#C8CDD6", .punctuation: "#A9AFBB",
    ])

    public static let vslikeLight = make("vslike-light", "VsLike Light", dark: false, [
        .background: "#FEFEFF", .text: "#1F2329", .cursor: "#CC8514", .selection: "#F2B34A47", .currentLine: "#334D800D",
        .lineNumber: "#0000004D", .activeLineNumber: "#000000B3", .bracketMatch: "#0000001A",
        .keyword: "#C2185B", .type: "#00796B", .interface: "#2E7D5B", .method: "#1E5FB8", .member: "#6A4BC4",
        .local: "#2A2F37", .parameter: "#7A4F12", .string: "#A35A00", .number: "#2E7D32", .comment: "#8A909A",
        .preprocessor: "#B35A1F", .namespace: "#4A515C", .punctuation: "#555B66",
    ])

    /// Dracula (draculatheme.com/spec).
    public static let dracula = make("dracula", "Dracula", dark: true, [
        .background: "#282A36", .text: "#F8F8F2", .cursor: "#F8F8F2", .selection: "#44475A", .currentLine: "#44475A80",
        .lineNumber: "#6272A4", .activeLineNumber: "#F8F8F2", .bracketMatch: "#6272A480",
        .keyword: "#FF79C6", .type: "#8BE9FD", .interface: "#8BE9FD", .method: "#50FA7B", .member: "#BD93F9",
        .local: "#F8F8F2", .parameter: "#FFB86C", .string: "#F1FA8C", .number: "#BD93F9", .comment: "#6272A4",
        .preprocessor: "#FF79C6", .namespace: "#F8F8F2", .punctuation: "#F8F8F2",
    ])

    /// Monokai (the classic TextMate/Sublime palette).
    public static let monokai = make("monokai", "Monokai", dark: true, [
        .background: "#272822", .text: "#F8F8F2", .cursor: "#F8F8F0", .selection: "#49483E", .currentLine: "#3E3D32",
        .lineNumber: "#90908A", .activeLineNumber: "#F8F8F2", .bracketMatch: "#75715E80",
        .keyword: "#F92672", .type: "#66D9EF", .interface: "#66D9EF", .method: "#A6E22E", .member: "#F8F8F2",
        .local: "#F8F8F2", .parameter: "#FD971F", .string: "#E6DB74", .number: "#AE81FF", .comment: "#75715E",
        .preprocessor: "#F92672", .namespace: "#F8F8F2", .punctuation: "#F8F8F2",
    ])

    /// One Dark (Atom's dark syntax theme).
    public static let oneDark = make("one-dark", "One Dark", dark: true, [
        .background: "#282C34", .text: "#ABB2BF", .cursor: "#528BFF", .selection: "#3E4451", .currentLine: "#2C313C",
        .lineNumber: "#4B5263", .activeLineNumber: "#ABB2BF", .bracketMatch: "#515A6B",
        .keyword: "#C678DD", .type: "#E5C07B", .interface: "#E5C07B", .method: "#61AFEF", .member: "#E06C75",
        .local: "#ABB2BF", .parameter: "#D19A66", .string: "#98C379", .number: "#D19A66", .comment: "#5C6370",
        .preprocessor: "#C678DD", .namespace: "#E5C07B", .punctuation: "#ABB2BF",
    ])

    /// Nord (nordtheme.com, colours nord0–nord15).
    public static let nord = make("nord", "Nord", dark: true, [
        .background: "#2E3440", .text: "#D8DEE9", .cursor: "#D8DEE9", .selection: "#434C5ECC", .currentLine: "#3B4252",
        .lineNumber: "#4C566A", .activeLineNumber: "#D8DEE9", .bracketMatch: "#4C566A",
        .keyword: "#81A1C1", .type: "#8FBCBB", .interface: "#8FBCBB", .method: "#88C0D0", .member: "#D8DEE9",
        .local: "#D8DEE9", .parameter: "#D8DEE9", .string: "#A3BE8C", .number: "#B48EAD", .comment: "#616E88",
        .preprocessor: "#5E81AC", .namespace: "#8FBCBB", .punctuation: "#ECEFF4",
    ])

    /// Solarized Light (ethanschoonover.com/solarized).
    public static let solarizedLight = make("solarized-light", "Solarized Light", dark: false, [
        .background: "#FDF6E3", .text: "#657B83", .cursor: "#657B83", .selection: "#E3DCC7", .currentLine: "#EEE8D5",
        .lineNumber: "#93A1A1", .activeLineNumber: "#586E75", .bracketMatch: "#D9D2BE",
        .keyword: "#859900", .type: "#B58900", .interface: "#B58900", .method: "#268BD2", .member: "#6C71C4",
        .local: "#657B83", .parameter: "#657B83", .string: "#2AA198", .number: "#D33682", .comment: "#93A1A1",
        .preprocessor: "#CB4B16", .namespace: "#586E75", .punctuation: "#657B83",
    ])
}
