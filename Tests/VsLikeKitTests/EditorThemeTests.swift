import Foundation
import Testing
@testable import VsLikeKit

struct EditorThemeTests {
    @Test("Hex colours parse with and without alpha and print back")
    func hexRoundTrip() {
        #expect(ThemeColor(hex: "#282A36") == ThemeColor(red: 0x28, green: 0x2A, blue: 0x36))
        #expect(ThemeColor(hex: "434C5ECC") == ThemeColor(red: 0x43, green: 0x4C, blue: 0x5E, alpha: 0xCC))
        #expect(ThemeColor(hex: "#282A36")?.hex == "#282A36")
        #expect(ThemeColor(hex: "#434C5ECC")?.hex == "#434C5ECC")
    }

    @Test("Invalid hex colours are rejected", arguments: ["", "#12345", "#GGGGGG", "#1234567", "#123456789"])
    func invalidHex(text: String) {
        #expect(ThemeColor(hex: text) == nil)
    }

    @Test("Every built-in theme defines every role")
    func presetsAreComplete() {
        for theme in [EditorTheme.vslikeDark, .vslikeLight] + EditorTheme.presets {
            #expect(Set(theme.colors.keys) == Set(EditorTheme.Role.allCases), "\(theme.name)")
        }
    }

    @Test("Five presets with unique ids, besides VsLike and Custom")
    func presetIDs() {
        let ids = EditorTheme.presets.map(\.id)
        #expect(ids.count == 5)
        #expect(Set(ids).count == 5)
        #expect(!ids.contains(EditorTheme.automaticID))
        #expect(!ids.contains(EditorTheme.customID))
    }

    @Test("A theme encodes roles as JSON keys and decodes unchanged")
    func codableRoundTrip() throws {
        let theme = EditorTheme.dracula.renamed(id: EditorTheme.customID, name: "Mine")
        let data = try JSONEncoder().encode(theme)
        let json = try #require(String(data: data, encoding: .utf8))
        #expect(json.contains(##""keyword":"#FF79C6""##))
        #expect(try JSONDecoder().decode(EditorTheme.self, from: data) == theme)
    }

    @Test("Missing roles fall back to VsLike's theme of the same brightness")
    func missingRolesFallBack() throws {
        let json = ##"{"id":"custom","name":"Mine","isDark":true,"colors":{"keyword":"#112233"}}"##
        let theme = try JSONDecoder().decode(EditorTheme.self, from: Data(json.utf8))
        #expect(theme[.keyword] == ThemeColor(hex: "#112233"))
        #expect(theme[.background] == EditorTheme.vslikeDark[.background])
    }

    @Test("A bad colour in stored JSON fails to decode instead of becoming black")
    func badColourFails() {
        let json = ##"{"id":"custom","name":"Mine","isDark":true,"colors":{"keyword":"red"}}"##
        #expect(throws: DecodingError.self) { try JSONDecoder().decode(EditorTheme.self, from: Data(json.utf8)) }
    }

    @Test("Choosing a theme by id")
    func variants() {
        let custom = EditorTheme.nord.renamed(id: EditorTheme.customID, name: "Mine")
        let automatic = EditorTheme.variants(forID: EditorTheme.automaticID, custom: custom)
        #expect(automatic.light == .vslikeLight && automatic.dark == .vslikeDark)
        let dracula = EditorTheme.variants(forID: "dracula", custom: custom)
        #expect(dracula.light == .dracula && dracula.dark == .dracula)
        #expect(EditorTheme.variants(forID: EditorTheme.customID, custom: custom).dark == custom)
        #expect(EditorTheme.variants(forID: "removed-theme", custom: custom).dark == .vslikeDark)
    }

    @Test("renamed copies every role, including fallbacks")
    func renamedIsComplete() {
        let sparse = EditorTheme(id: "x", name: "x", isDark: false, colors: [.keyword: ThemeColor(red: 1, green: 2, blue: 3)])
        let copy = sparse.renamed(id: "custom", name: "Mine")
        #expect(copy.colors.count == EditorTheme.Role.allCases.count)
        #expect(copy[.keyword] == ThemeColor(red: 1, green: 2, blue: 3))
        #expect(copy[.text] == EditorTheme.vslikeLight[.text])
    }
}
