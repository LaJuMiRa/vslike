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
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        language = Language(rawValue: defaults.string(forKey: "language") ?? "") ?? .system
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

    func applyAppearance() {
        switch appearance {
        case .system: NSApp?.appearance = nil
        case .light: NSApp?.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp?.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
