import AppKit
import Observation
import SwiftTerm
import VsLikeKit

/// One terminal: an interactive login shell or a program started by Run, in a tab of the panel or in its own window.
@MainActor
@Observable
final class TerminalSession: Identifiable {
    let id = UUID()
    var title: String
    let isRun: Bool
    /// Shown in a separate window instead of a tab of the terminal panel (Settings › Run).
    let isWindowed: Bool
    private(set) var isRunning = true
    private(set) var exitCode: Int32?
    @ObservationIgnored let view: LocalProcessTerminalView
    @ObservationIgnored private var delegateBox: TerminalDelegate?
    @ObservationIgnored private var exitMonitor: DispatchSourceProcess?

    init(title: String, isRun: Bool, isWindowed: Bool = false, font: NSFont) {
        self.title = title
        self.isRun = isRun
        self.isWindowed = isWindowed
        view = LocalProcessTerminalView(frame: NSRect(x: 0, y: 0, width: 800, height: 300))
        view.font = font
        view.optionAsMetaKey = false
        applyColors()
        let delegate = TerminalDelegate(session: self)
        delegateBox = delegate
        view.processDelegate = delegate
    }

    func applyColors() {
        let theme = Preferences.shared.currentTheme
        view.nativeBackgroundColor = NSColor(theme[.background])
        view.nativeForegroundColor = NSColor(theme[.text])
        view.caretColor = NSColor(theme[.cursor])
        view.selectedTextBackgroundColor = Palette.selection
    }

    fileprivate func finished(_ code: Int32?) {
        guard isRunning else { return }
        isRunning = false
        exitCode = code
        exitMonitor?.cancel()
        exitMonitor = nil
    }

    /// WIFEXITED / WEXITSTATUS of a `waitpid` status; a signal ends the program with 128 + signal, as in a shell.
    nonisolated static func exitCode(fromStatus status: Int32) -> Int32 {
        (status & 0x7f) == 0 ? (status >> 8) & 0xff : 128 + (status & 0x7f)
    }

    /// Watches the process for its exit and collects its status. SwiftTerm 1.11 stops its own watcher when the
    /// terminal reaches end of file, which often happens first, and then never reports the exit (the tab kept
    /// "running" and the process stayed a zombie).
    func monitorExit() {
        let pid = processID
        guard pid > 0 else { return }
        let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .main)
        source.setEventHandler { [weak self] in
            var status: Int32 = 0
            let code = waitpid(pid, &status, WNOHANG) == pid ? TerminalSession.exitCode(fromStatus: status) : nil
            MainActor.assumeIsolated { self?.finished(code) }
        }
        exitMonitor = source
        source.activate()
    }

    /// The process ID of the program (0 before it started).
    var processID: Int32 { view.process?.shellPid ?? 0 }

    func terminate() {
        if isRunning {
            view.terminate()
        }
    }
}

/// Bridges SwiftTerm's delegate (called on the main thread) to the session.
@MainActor
private final class TerminalDelegate: NSObject, @preconcurrency LocalProcessTerminalViewDelegate {
    weak var session: TerminalSession?

    init(session: TerminalSession) {
        self.session = session
    }

    func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}

    func setTerminalTitle(source: LocalProcessTerminalView, title: String) {
        if let session, !session.isRun, !title.isEmpty {
            session.title = title
        }
    }

    func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

    func processTerminated(source: TerminalView, exitCode: Int32?) {
        // SwiftTerm passes the raw waitpid status.
        session?.finished(exitCode.map(TerminalSession.exitCode(fromStatus:)))
    }
}

/// The terminal tabs of the bottom panel and the run windows.
@MainActor
@Observable
final class TerminalController {
    @ObservationIgnored private unowned let workspace: Workspace
    /// All sessions, the windowed ones included (Stop and the debugger treat them alike).
    private(set) var sessions: [TerminalSession] = []
    var activeID: UUID?
    @ObservationIgnored private var windows: [UUID: NSWindow] = [:]
    @ObservationIgnored private var closeObservers: [UUID: NSObjectProtocol] = [:]

    private static let windowFrameName = "VsLikeRunWindow"

    init(workspace: Workspace) {
        self.workspace = workspace
    }

    /// The sessions shown as tabs of the terminal panel.
    var panelSessions: [TerminalSession] { sessions.filter { !$0.isWindowed } }

    var active: TerminalSession? { panelSessions.first { $0.id == activeID } }

    private var directory: URL {
        workspace.rootURL ?? FileManager.default.homeDirectoryForCurrentUser
    }

    private func environment(extra: [String: String] = [:]) -> [String] {
        var environment = (try? CommandRunner.dotnet())?.childEnvironment() ?? ProcessInfo.processInfo.environment
        environment["TERM"] = "xterm-256color"
        environment["COLORTERM"] = "truecolor"
        environment["TERM_PROGRAM"] = "VsLike"
        environment["LANG"] = environment["LANG"] ?? "en_US.UTF-8"
        for (key, value) in extra {
            environment[key] = value
        }
        return environment.map { "\($0.key)=\($0.value)" }
    }

    /// Opens a login shell in the solution folder.
    @discardableResult
    func newShell() -> TerminalSession {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let session = TerminalSession(title: URL(fileURLWithPath: shell).lastPathComponent, isRun: false, font: terminalFont)
        session.view.startProcess(executable: shell, args: ["-l"], environment: environment(), execName: "-" + URL(fileURLWithPath: shell).lastPathComponent, currentDirectory: directory.path)
        session.monitorExit()
        add(session)
        return session
    }

    /// Starts `dotnet <arguments>` in a new tab, or in a separate window when Settings › Run asks for one (also for
    /// an external terminal app, which the debugger cannot attach through). Replaces a finished run with the same title.
    @discardableResult
    func run(title: String, arguments: [String], in directory: URL, environment extra: [String: String] = [:]) -> TerminalSession? {
        guard let dotnet = DotnetLocator.locate() else {
            workspace.alert = AlertMessage(title: title, message: CommandError.dotnetNotFound.localizedDescription)
            return nil
        }
        var oldFrame: NSRect?
        for old in sessions where old.isRun && !old.isRunning && old.title == title {
            oldFrame = windows[old.id]?.frame ?? oldFrame
            close(old)
        }
        let session = TerminalSession(title: title, isRun: true, isWindowed: workspace.preferences.runTarget != .panel, font: terminalFont)
        session.view.startProcess(executable: dotnet.path, args: arguments, environment: environment(extra: extra), currentDirectory: directory.path)
        session.monitorExit()
        if session.isWindowed {
            openWindow(for: session, frame: oldFrame)
        }
        add(session)
        return session
    }

    /// Starts `dotnet <arguments>` in the terminal app chosen in Settings › Run, through a start script. VsLike cannot
    /// stop the program there; the window shows the exit code and closes with Return.
    func runExternally(title: String, arguments: [String], in directory: URL) async -> Bool {
        let app = workspace.preferences.externalTerminal
        do {
            let dotnet = try CommandRunner.dotnet()
            let contents = ExternalTerminalScript.contents(
                executable: dotnet.executable.path,
                arguments: arguments,
                directory: directory.path,
                environment: dotnet.environment,
                pathPrefix: dotnet.executable.deletingLastPathComponent().path,
                texts: ExternalTerminalScript.Texts(
                    exited: String(localized: "Program exited with code"),
                    pressReturn: String(localized: "Press Return to close this window.")
                )
            )
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("VsLike Run")
            let script = try ExternalTerminalScript.write(contents, to: folder, name: "vslike-run-\(UUID().uuidString.prefix(8))")
            do {
                _ = try await NSWorkspace.shared.open([script], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                try? FileManager.default.removeItem(at: script)
                throw error
            }
            return true
        } catch {
            workspace.alert = AlertMessage(title: title, message: String(localized: "\(app.deletingPathExtension().lastPathComponent) could not start the program: \(error.localizedDescription)"))
            return false
        }
    }

    private func add(_ session: TerminalSession) {
        sessions.append(session)
        show(session)
    }

    /// Brings a session to the front: its window, or its tab in the terminal panel.
    func show(_ session: TerminalSession) {
        if let window = windows[session.id] {
            window.makeKeyAndOrderFront(nil)
            window.makeFirstResponder(session.view)
            return
        }
        activeID = session.id
        workspace.bottomTab = .terminal
        workspace.isBottomPanelVisible = true
        DispatchQueue.main.async {
            session.view.window?.makeFirstResponder(session.view)
        }
    }

    /// A window for a run session; closing it ends the program. A replaced run's window keeps its place, a new one
    /// opens where the last run window was.
    private func openWindow(for session: TerminalSession, frame: NSRect?) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 820, height: 480), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.title = session.title
        window.isReleasedWhenClosed = false
        window.backgroundColor = session.view.nativeBackgroundColor
        window.contentView = session.view
        if let frame {
            window.setFrame(frame, display: false)
        } else if !window.setFrameUsingName(Self.windowFrameName) {
            window.center()
        }
        window.setFrameAutosaveName(Self.windowFrameName)
        windows[session.id] = window
        closeObservers[session.id] = NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification, object: window, queue: .main) { [weak self, weak session] _ in
            MainActor.assumeIsolated {
                // The window is already closing: forget it first, so that close(_:) does not close it again.
                guard let self, let session, self.windows.removeValue(forKey: session.id) != nil else { return }
                self.close(session)
            }
        }
    }

    func close(_ session: TerminalSession) {
        session.terminate()
        sessions.removeAll { $0.id == session.id }
        if let observer = closeObservers.removeValue(forKey: session.id) {
            NotificationCenter.default.removeObserver(observer)
        }
        windows.removeValue(forKey: session.id)?.close()
        if activeID == session.id {
            activeID = panelSessions.last?.id
        }
    }

    func stopRuns() {
        for session in sessions where session.isRun && session.isRunning {
            session.terminate()
        }
    }

    var hasRunningProgram: Bool { sessions.contains { $0.isRun && $0.isRunning } }

    private var terminalFont: NSFont {
        NSFont.monospacedSystemFont(ofSize: max(11, workspace.preferences.fontSize - 1), weight: .regular)
    }
}
