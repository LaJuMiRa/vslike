import Foundation

/// A shell script that runs a program in a terminal app of the user's choice (Terminal, iTerm2, Ghostty, …).
/// All of them open an executable file without extension (`public.unix-executable`) in a new window and run it.
/// The script deletes itself, keeps the window open after the program ended and shows the exit code.
public enum ExternalTerminalScript {
    public struct Texts: Sendable {
        /// Followed by the exit code, e.g. "Program exited with code".
        public let exited: String
        public let pressReturn: String

        public init(exited: String, pressReturn: String) {
            self.exited = exited
            self.pressReturn = pressReturn
        }
    }

    /// - Parameters:
    ///   - environment: exported before the program starts (the terminal's own login environment stays otherwise).
    ///   - pathPrefix: folder put in front of `PATH`, e.g. the dotnet folder.
    public static func contents(
        executable: String,
        arguments: [String],
        directory: String,
        environment: [String: String],
        pathPrefix: String?,
        texts: Texts
    ) -> String {
        var lines = ["#!/bin/sh", "rm -f -- \"$0\"", "cd \(quoted(directory)) || exit 1"]
        lines += environment.keys.sorted().filter(isValidName).map { "export \($0)=\(quoted(environment[$0] ?? ""))" }
        if let pathPrefix {
            lines.append("export PATH=\(quoted(pathPrefix)):\"$PATH\"")
        }
        lines.append(([executable] + arguments).map(quoted).joined(separator: " "))
        lines.append("code=$?")
        lines.append("printf '\\n%s %s\\n%s' \(quoted(texts.exited)) \"$code\" \(quoted(texts.pressReturn))")
        lines.append("read -r _")
        return lines.joined(separator: "\n") + "\n"
    }

    /// Writes the script as an executable file without extension into `folder`.
    public static func write(_ contents: String, to folder: URL, name: String) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try Data(contents.utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
        return url
    }

    /// Single quotes for sh: nothing inside is expanded; a quote becomes `'\''`.
    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func isValidName(_ name: String) -> Bool {
        guard let first = name.unicodeScalars.first, first == "_" || CharacterSet.letters.contains(first) else { return false }
        return name.unicodeScalars.allSatisfy { $0 == "_" || ($0.isASCII && CharacterSet.alphanumerics.contains($0)) }
    }
}
