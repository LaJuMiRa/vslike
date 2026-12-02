import AppKit
import Testing
@testable import VsLike
import VsLikeKit

@MainActor
struct ThemePreferencesTests {
    private let defaults = UserDefaults(suiteName: "vslike-tests-\(UUID().uuidString)")!

    @Test("The automatic VsLike theme is the default and leaves the appearance to the user")
    func defaultTheme() {
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.editorThemeID == EditorTheme.automaticID)
        #expect(preferences.themeAppearanceIsDark == nil)
    }

    @Test("A chosen preset is remembered and sets the app's appearance")
    func presetIsRemembered() {
        let preferences = Preferences(defaults: defaults)
        let revision = preferences.themeRevision
        preferences.editorThemeID = EditorTheme.solarizedLight.id
        #expect(preferences.themeRevision == revision + 1)
        #expect(preferences.themeAppearanceIsDark == false)
        #expect(preferences.currentTheme == .solarizedLight)
        #expect(Preferences(defaults: defaults).editorThemeID == EditorTheme.solarizedLight.id)
    }

    @Test("Changing a colour of a preset makes a custom copy of it and chooses it")
    func setColorCopiesPreset() throws {
        let preferences = Preferences(defaults: defaults)
        preferences.editorThemeID = EditorTheme.dracula.id
        let red = try #require(ThemeColor(hex: "#FF0000"))
        preferences.setColor(red, for: .keyword)

        #expect(preferences.editorThemeID == EditorTheme.customID)
        #expect(preferences.customTheme[.keyword] == red)
        #expect(preferences.customTheme[.string] == EditorTheme.dracula[.string])
        #expect(preferences.customTheme.isDark)
        #expect(EditorTheme.dracula[.keyword] != red, "the preset itself stays unchanged")

        let reloaded = Preferences(defaults: defaults)
        #expect(reloaded.editorThemeID == EditorTheme.customID)
        #expect(reloaded.currentTheme[.keyword] == red)
    }

    @Test("Further changes edit the custom theme instead of starting over")
    func setColorKeepsCustom() throws {
        let preferences = Preferences(defaults: defaults)
        preferences.editorThemeID = EditorTheme.nord.id
        preferences.setColor(try #require(ThemeColor(hex: "#010203")), for: .keyword)
        preferences.setColor(try #require(ThemeColor(hex: "#040506")), for: .comment)
        #expect(preferences.customTheme[.keyword] == ThemeColor(hex: "#010203"))
        #expect(preferences.customTheme[.comment] == ThemeColor(hex: "#040506"))
        #expect(preferences.customTheme[.background] == EditorTheme.nord[.background])
    }

    @Test("Starting again from a preset replaces the custom colours")
    func resetCustomTheme() throws {
        let preferences = Preferences(defaults: defaults)
        preferences.editorThemeID = EditorTheme.monokai.id
        preferences.setColor(try #require(ThemeColor(hex: "#010203")), for: .keyword)
        preferences.resetCustomTheme(to: .solarizedLight)
        #expect(preferences.editorThemeID == EditorTheme.customID)
        #expect(preferences.customTheme[.keyword] == EditorTheme.solarizedLight[.keyword])
        #expect(preferences.themeAppearanceIsDark == false)
    }

    @Test("Editor colours follow the chosen theme")
    func editorColorsFollowTheme() {
        let preferences = Preferences(defaults: defaults)
        preferences.editorThemeID = EditorTheme.dracula.id
        let background = preferences.editorColors[.background].usingColorSpace(.sRGB)
        #expect(background.flatMap(ThemeColor.init) == EditorTheme.dracula[.background])
    }

    @Test("A damaged stored custom theme falls back instead of failing")
    func damagedCustomTheme() {
        defaults.set(Data("not json".utf8), forKey: "customEditorTheme")
        defaults.set(EditorTheme.customID, forKey: "editorTheme")
        let preferences = Preferences(defaults: defaults)
        #expect(preferences.customTheme.colors.count == EditorTheme.Role.allCases.count)
    }
}
