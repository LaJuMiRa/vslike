import Foundation
import Testing
import VsLikeKit
@testable import VsLike

@MainActor
@Suite("Editor tabs: problem count")
struct TabProblemCountTests {
    @Test func tabProblemCountIsOnByDefaultAndTheSwitchIsStored() throws {
        let suite = "vslike-tests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = Preferences(defaults: defaults)
        #expect(preferences.showProblemCountInTabs)
        preferences.showProblemCountInTabs = false
        #expect(!Preferences(defaults: defaults).showProblemCountInTabs)
    }

    @Test func countsErrorsAndWarningsOfOneFile() {
        let store = DiagnosticsStore()
        func diagnostic(_ severity: DiagnosticSeverity, _ path: String) -> Diagnostic {
            Diagnostic(code: "CS0001", message: "m", severity: severity, filePath: path, startLine: 1, startColumn: 1, category: "Compiler")
        }
        store.setLive([diagnostic(.error, "/a.cs"), diagnostic(.error, "/a.cs"), diagnostic(.warning, "/a.cs"), diagnostic(.hidden, "/a.cs")], for: "/a.cs")
        store.setLive([diagnostic(.warning, "/b.cs")], for: "/b.cs")

        #expect(store.problemCounts(for: "/a.cs") == DiagnosticsStore.ProblemCounts(errors: 2, warnings: 1))
        #expect(store.problemCounts(for: "/b.cs") == DiagnosticsStore.ProblemCounts(errors: 0, warnings: 1))
        #expect(store.problemCounts(for: "/c.cs") == DiagnosticsStore.ProblemCounts(errors: 0, warnings: 0))
    }
}
