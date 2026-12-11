import AppKit
import Observation
import VsLikeKit

/// Global settings (UserDefaults). Per-solution settings live in `.vslike/settings.json`.
@MainActor
@Observable
final class Preferences {
    static let shared = Preferences()

    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
    }

    enum Language: String, CaseIterable, Identifiable {
        case system, en, de
        var id: String { rawValue }
    }

    /// Where Run starts the program: a tab of the terminal panel, a separate VsLike window, or a terminal app.
    enum RunTarget: String, CaseIterable, Identifiable {
        case panel, window, external
        var id: String { rawValue }
    }

    static let defaultExternalTerminal = URL(fileURLWithPath: "/System/Applications/Utilities/Terminal.app")

    private let defaults: UserDefaults

    var styleCopByDefault: Bool { didSet { defaults.set(styleCopByDefault, forKey: "styleCopByDefault") } }
    var fontSize: Double { didSet { defaults.set(fontSize, forKey: "fontSize") } }
    var showMinimapOfDiagnostics: Bool { didSet { defaults.set(showMinimapOfDiagnostics, forKey: "showDiagnosticStripe") } }
    var autoCloseBrackets: Bool { didSet { defaults.set(autoCloseBrackets, forKey: "autoCloseBrackets") } }
    var formatOnSave: Bool { didSet { defaults.set(formatOnSave, forKey: "formatOnSave") } }
    /// Editor: save changed files one second after the last change.
    var autoSave: Bool { didSet { defaults.set(autoSave, forKey: "autoSave") } }
    /// Editor tabs: the file's error count (or warning count, if it has no errors) next to the file name, as in the sidebar.
    var showProblemCountInTabs: Bool { didSet { defaults.set(showProblemCountInTabs, forKey: "showProblemCountInTabs") } }
    /// Class diagram: a type or inheritance tool stays selected after use instead of switching back to selection.
    var diagramToolStaysActive: Bool { didSet { defaults.set(diagramToolStaysActive, forKey: "diagramToolStaysActive") } }
    /// Class diagram: hints (label and system tooltip) when hovering the toolbar buttons.
    var diagramToolbarHints: Bool { didSet { defaults.set(diagramToolbarHints, forKey: "diagramToolbarHints") } }
    /// Class diagram: ask before a type is deleted from the code (the deletion can be undone either way).
    var diagramConfirmDelete: Bool { didSet { defaults.set(diagramConfirmDelete, forKey: "diagramConfirmDelete") } }
    var runTarget: RunTarget { didSet { defaults.set(runTarget.rawValue, forKey: "runTarget") } }
    /// The terminal app for `RunTarget.external`.
    var externalTerminal: URL { didSet { defaults.set(externalTerminal.path, forKey: "externalTerminal") } }
    var appearance: Appearance {
        didSet {
            defaults.set(appearance.rawValue, forKey: "appearance")
            applyAppearance()
        }
    }

    /// UI language; takes effect after a restart (macOS picks the localization at launch).
    var language: Language {
        didSet {
            defaults.set(language.rawValue, forKey: "language")
            if language == .system {
                defaults.removeObject(forKey: "AppleLanguages")
            } else {
                defaults.set([language.rawValue], forKey: "AppleLanguages")
            }
        }
    }

    /// Editor colours: `EditorTheme.automaticID`, the id of a preset, or `EditorTheme.customID`.
    var editorThemeID: String {
        didSet {
            defaults.set(editorThemeID, forKey: "editorTheme")
            themeChanged()
        }
    }

    /// The user's own theme, edited in Settings › Themes. Stored as JSON.
    var customTheme: EditorTheme {
        didSet {
            if let data = try? JSONEncoder().encode(customTheme) {
                defaults.set(data, forKey: "customEditorTheme")
            }
            if editorThemeID == EditorTheme.customID {
                themeChanged()
            }
        }
    }

    /// The colours of the chosen theme, resolved for AppKit and SwiftUI.
    private(set) var editorColors: EditorColors
    /// Increases with every change of the editor colours, so that editors can tell whether to recolour.
    private(set) var themeRevision = 0

    var recentSolutions: [String] { didSet { defaults.set(recentSolutions, forKey: "recentSolutions") } }

    /// Folder suggested for new solutions (default ~/Developer).
    var projectsFolder: URL { didSet { defaults.set(projectsFolder.path, forKey: "projectsFolder") } }

    /// Written into a new solution's stylecop.json (file header rules).
    var styleCopCompanyName: String { didSet { defaults.set(styleCopCompanyName, forKey: "styleCopCompanyName") } }
    var styleCopCopyrightText: String { didSet { defaults.set(styleCopCopyrightText, forKey: "styleCopCopyrightText") } }

    static let defaultProjectsFolder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Developer")

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        styleCopByDefault = defaults.object(forKey: "styleCopByDefault") as? Bool ?? false
        fontSize = defaults.object(forKey: "fontSize") as? Double ?? 13
        showMinimapOfDiagnostics = defaults.object(forKey: "showDiagnosticStripe") as? Bool ?? true
        autoCloseBrackets = defaults.object(forKey: "autoCloseBrackets") as? Bool ?? true
        formatOnSave = defaults.object(forKey: "formatOnSave") as? Bool ?? false
        autoSave = defaults.object(forKey: "autoSave") as? Bool ?? false
        showProblemCountInTabs = defaults.object(forKey: "showProblemCountInTabs") as? Bool ?? true
        diagramToolStaysActive = defaults.object(forKey: "diagramToolStaysActive") as? Bool ?? false
        diagramToolbarHints = defaults.object(forKey: "diagramToolbarHints") as? Bool ?? true
        diagramConfirmDelete = defaults.object(forKey: "diagramConfirmDelete") as? Bool ?? true
        runTarget = RunTarget(rawValue: defaults.string(forKey: "runTarget") ?? "") ?? .panel
        externalTerminal = defaults.string(forKey: "externalTerminal").map { URL(fileURLWithPath: $0) } ?? Self.defaultExternalTerminal
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        language = Language(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
        let themeID = defaults.string(forKey: "editorTheme") ?? EditorTheme.automaticID
        let custom = defaults.data(forKey: "customEditorTheme").flatMap { try? JSONDecoder().decode(EditorTheme.self, from: $0) }
            ?? EditorTheme.vslikeDark.renamed(id: EditorTheme.customID, name: EditorTheme.customName)
        editorThemeID = themeID
        customTheme = custom
        editorColors = EditorColors(EditorTheme.variants(forID: themeID, custom: custom))
        recentSolutions = defaults.stringArray(forKey: "recentSolutions") ?? []
        styleCopCompanyName = defaults.string(forKey: "styleCopCompanyName") ?? NSFullUserName()
        styleCopCopyrightText = defaults.string(forKey: "styleCopCopyrightText") ?? StyleCopSettingsFile.defaultCopyrightText
        projectsFolder = defaults.string(forKey: "projectsFolder").map { URL(fileURLWithPath: $0) } ?? Self.defaultProjectsFolder
    }

    var editorFont: NSFont { NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular) }

    /// Culture for Roslyn messages and the dotnet CLI ("de" or "en").
    var effectiveLanguage: String {
        if language != .system {
            return language.rawValue
        }
        return Locale.preferredLanguages.first?.hasPrefix("de") == true ? "de" : "en"
    }

    func noteRecent(_ path: String) {
        recentSolutions = [path] + recentSolutions.filter { $0 != path }.prefix(9)
    }

    /// The theme whose colours the editor shows now (for the automatic theme the variant of the current appearance).
    var currentTheme: EditorTheme {
        let variants = EditorTheme.variants(forID: editorThemeID, custom: customTheme)
        return NSApp?.effectiveAppearance.isDark ?? true ? variants.dark : variants.light
    }

    /// Light or dark appearance a chosen theme imposes on the whole app; nil for the automatic theme.
    var themeAppearanceIsDark: Bool? {
        editorThemeID == EditorTheme.automaticID ? nil : EditorTheme.variants(forID: editorThemeID, custom: customTheme).dark.isDark
    }

    /// Changes one colour. With a preset or the automatic theme chosen, the custom theme starts as a copy of the theme
    /// shown now and becomes the chosen one.
    func setColor(_ color: ThemeColor, for role: EditorTheme.Role) {
        var theme = editorThemeID == EditorTheme.customID ? customTheme : currentTheme.renamed(id: EditorTheme.customID, name: EditorTheme.customName)
        theme[role] = color
        customTheme = theme
        editorThemeID = EditorTheme.customID
    }

    /// Replaces the custom theme by a copy of a preset and chooses it.
    func resetCustomTheme(to preset: EditorTheme) {
        customTheme = preset.renamed(id: EditorTheme.customID, name: EditorTheme.customName)
        editorThemeID = EditorTheme.customID
    }

    private func themeChanged() {
        editorColors = EditorColors(EditorTheme.variants(forID: editorThemeID, custom: customTheme))
        themeRevision += 1
        applyAppearance()
    }

    func applyAppearance() {
        if let dark = themeAppearanceIsDark {
            NSApp?.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            return
        }
        switch appearance {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
