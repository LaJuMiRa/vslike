import AppKit
import SwiftUI
import VsLikeKit

/// Settings › Themes: choose the editor theme, preview it and change single colours (which makes it the custom theme).
struct ThemeSettings: View {
    @Environment(Preferences.self) private var preferences

    var body: some View {
        @Bindable var preferences = preferences
        Form {
            Picker("Theme", selection: $preferences.editorThemeID) {
                Text("VsLike (light or dark with the appearance)").tag(EditorTheme.automaticID)
                ForEach(EditorTheme.presets) { theme in
                    Text(theme.name).tag(theme.id)
                }
                Text(EditorTheme.customName).tag(EditorTheme.customID)
            }
            ThemePreview(theme: preferences.currentTheme)
            if preferences.editorThemeID == EditorTheme.customID {
                Toggle("Dark appearance", isOn: $preferences.customTheme.isDark)
                Menu("Start again from") {
                    ForEach([EditorTheme.vslikeLight, .vslikeDark] + EditorTheme.presets) { theme in
                        Button(theme.name) { preferences.resetCustomTheme(to: theme) }
                    }
                }
            }
            Text("Changing a colour turns the theme into your own theme (Custom), starting from the colours shown. A theme other than VsLike also sets the app's appearance to light or dark.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Section("Editor") {
                ForEach(Self.surfaceRoles, id: \.self, content: colorRow)
            }
            Section("Syntax") {
                ForEach(Self.syntaxRoles, id: \.self, content: colorRow)
            }
        }
    }

    static let surfaceRoles: [EditorTheme.Role] = [.background, .text, .cursor, .selection, .currentLine, .lineNumber, .activeLineNumber, .bracketMatch]
    static let syntaxRoles: [EditorTheme.Role] = EditorTheme.Role.allCases.filter { !surfaceRoles.contains($0) }

    private func colorRow(_ role: EditorTheme.Role) -> some View {
        ColorPicker(role.title, selection: Binding(
            get: { Color(nsColor: NSColor(preferences.currentTheme[role])) },
            set: { color in
                if let value = ThemeColor(NSColor(color)), value != preferences.currentTheme[role] {
                    preferences.setColor(value, for: role)
                }
            }
        ), supportsOpacity: true)
    }
}

/// A few lines of C# in the theme's colours.
private struct ThemePreview: View {
    let theme: EditorTheme

    private static let sample: [[(String, EditorTheme.Role)]] = [
        [("// ", .comment), ("Greets the caller.", .comment)],
        [("public ", .keyword), ("class ", .keyword), ("Greeter", .type), (" : ", .punctuation), ("IGreeter", .interface)],
        [("{", .punctuation)],
        [("    private ", .keyword), ("int ", .keyword), ("count", .member), (" = ", .punctuation), ("42", .number), (";", .punctuation)],
        [("    public ", .keyword), ("string ", .keyword), ("Greet", .method), ("(", .punctuation), ("string ", .keyword), ("name", .parameter), (")", .punctuation)],
        [("    {", .punctuation)],
        [("        var ", .keyword), ("text", .local), (" = ", .punctuation), ("$\"Hello, {name}\"", .string), (";", .punctuation)],
        [("        return ", .keyword), ("text", .local), (";", .punctuation)],
        [("    }", .punctuation)],
        [("}", .punctuation)],
    ]

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            VStack(alignment: .trailing, spacing: 2) {
                ForEach(Self.sample.indices, id: \.self) { index in
                    Text("\(index + 1)").foregroundStyle(color(index == 3 ? .activeLineNumber : .lineNumber))
                }
            }
            .padding(.horizontal, 8)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Self.sample.indices, id: \.self) { index in
                    line(Self.sample[index])
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(index == 3 ? color(.currentLine) : .clear)
                }
            }
        }
        .font(.system(size: 11.5, design: .monospaced))
        .padding(.vertical, 8)
        .background(color(.background), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
    }

    private func line(_ parts: [(String, EditorTheme.Role)]) -> Text {
        parts.reduce(Text("")) { result, part in
            Text("\(result)\(Text(part.0).foregroundStyle(color(part.1)))")
        }
    }

    private func color(_ role: EditorTheme.Role) -> Color { Color(nsColor: NSColor(theme[role])) }
}

extension ThemeColor {
    /// The colour in sRGB; nil for a colour without components (a pattern).
    init?(_ color: NSColor) {
        guard let rgb = color.usingColorSpace(.sRGB) else { return nil }
        func byte(_ value: CGFloat) -> UInt8 { UInt8((min(max(value, 0), 1) * 255).rounded()) }
        self.init(red: byte(rgb.redComponent), green: byte(rgb.greenComponent), blue: byte(rgb.blueComponent), alpha: byte(rgb.alphaComponent))
    }
}

extension EditorTheme.Role {
    var title: String {
        switch self {
        case .background: return String(localized: "Background")
        case .text: return String(localized: "Text")
        case .cursor: return String(localized: "Cursor")
        case .selection: return String(localized: "Selection")
        case .currentLine: return String(localized: "Current line")
        case .lineNumber: return String(localized: "Line numbers")
        case .activeLineNumber: return String(localized: "Line number of the current line")
        case .bracketMatch: return String(localized: "Matching bracket")
        case .keyword: return String(localized: "Keywords")
        case .type: return String(localized: "Classes, structs, enums")
        case .interface: return String(localized: "Interfaces")
        case .method: return String(localized: "Methods")
        case .member: return String(localized: "Fields, properties, events")
        case .local: return String(localized: "Local variables")
        case .parameter: return String(localized: "Parameters")
        case .string: return String(localized: "Strings")
        case .number: return String(localized: "Numbers")
        case .comment: return String(localized: "Comments")
        case .preprocessor: return String(localized: "Preprocessor directives")
        case .namespace: return String(localized: "Namespaces")
        case .punctuation: return String(localized: "Operators and punctuation")
        }
    }
}
