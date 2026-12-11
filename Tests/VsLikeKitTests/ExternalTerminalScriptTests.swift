import Foundation
import Testing
@testable import VsLikeKit

@Suite("Run in an external terminal: start script")
struct ExternalTerminalScriptTests {
    private let texts = ExternalTerminalScript.Texts(exited: "Exited with code", pressReturn: "Press Return.")

    @Test func quotingKeepsSpacesQuotesAndDollarSignsLiteral() {
        #expect(ExternalTerminalScript.quoted("a b") == "'a b'")
        #expect(ExternalTerminalScript.quoted("it's $HOME") == "'it'\\''s $HOME'")
    }

    /// Runs the script with /bin/sh as a terminal would: folder, environment, arguments and exit code arrive intact,
    /// the script waits for Return and deletes itself.
    @Test func scriptRunsTheProgramInTheFolderAndReportsTheExitCode() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vslike-script-\(UUID().uuidString)")
        let work = folder.appendingPathComponent("work dir")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        let contents = ExternalTerminalScript.contents(
            executable: "/bin/sh",
            arguments: ["-c", "pwd; echo \"$1|$GREETING|${PATH%%:*}\"; exit 3", "sh", "it's $HOME"],
            directory: work.path,
            environment: ["GREETING": "hello 'world'", "not valid": "x"],
            pathPrefix: "/opt/dotnet dir",
            texts: texts
        )
        let script = try ExternalTerminalScript.write(contents, to: folder, name: "Run")
        #expect(FileManager.default.isExecutableFile(atPath: script.path))

        let process = Process()
        process.executableURL = script
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        input.fileHandleForWriting.write(Data("\n".utf8))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)

        #expect(text.contains(work.resolvingSymlinksInPath().path) || text.contains(work.path))
        #expect(text.contains("it's $HOME|hello 'world'|/opt/dotnet dir"))
        #expect(text.contains("Exited with code 3"))
        #expect(text.hasSuffix("Press Return."))
        #expect(!contents.contains("not valid"))
        #expect(!FileManager.default.fileExists(atPath: script.path))
    }
}
