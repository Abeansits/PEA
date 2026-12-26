import Foundation

/// The Rex terminal can say what runs in a pane, so the typer can work in Claude Code and Codex there
/// and stay away from shells, password prompts, ssh and editors. Anything unclear counts as "stay away".
enum Rex {
    static let app = TypingPrefs.rex
    static let agents: Set<String> = ["claude", "codex"]

    struct Pane: Equatable {
        let session: String, block: String
        fileprivate var target: [String] { ["-s", session, "-b", block] }   // Rex looks for a pane in one session only
    }

    /// Variables, so the tests can stand in for Rex.
    static var command: ([String]) -> Data? = runCLI
    static var frontSession: () -> String? = savedFrontSession

    private static var lastNo: (session: String, at: Date)?

    /// The focused pane, if an agent is running in it. Takes about 50 ms, so a "no" holds for a second:
    /// in a shell this is asked at every key.
    static func agentPane(now: Date = Date()) -> Pane? {
        guard let session = frontSession() else { return nil }
        if let no = lastNo, no.session == session, now.timeIntervalSince(no.at) < 1 { return nil }
        lastNo = nil
        if let view = json(["session", "inspect", session, "--json"]),
           let active = view["active_window_id"] as? String,
           let window = (view["windows"] as? [[String: Any]])?.first(where: { $0["window_id"] as? String == active }),
           let block = window["focused_block_id"] as? String,
           let front = json(["block", "call"] + Pane(session: session, block: block).target + ["process"])?["foreground"] as? [String: Any],
           let name = front["name"] as? String, agents.contains(name) { return Pane(session: session, block: block) }
        lastNo = (session, now)
        return nil
    }

    /// Presses Enter in the pane, but only once `line` has shown up there since `before`. Calls back with whether it did.
    static func press(_ key: String, in pane: Pane, after line: String, before: Int, done: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInteractive).async {
            var sent = false
            let end = Date().addingTimeInterval(1.5)
            while !sent, Date() < end {
                if count(line, in: pane) > before {
                    usleep(200_000)     // Codex takes an Enter right behind a burst of text for part of a paste
                    sent = command(["send-key"] + pane.target + [key]) != nil
                    break
                }
                usleep(20_000)
            }
            DispatchQueue.main.async { done(sent) }
        }
    }

    /// How often the end of the line is on the pane's screen. Wrapping and box edges are ignored.
    static func count(_ line: String, in pane: Pane) -> Int {
        let tail = String(letters(line).suffix(16))
        guard !tail.isEmpty, let data = command(["capture"] + pane.target) else { return .max }
        return letters(String(decoding: data, as: UTF8.self)).components(separatedBy: tail).count - 1
    }

    private static func letters(_ s: String) -> String { s.filter { $0.isLetter || $0.isNumber } }

    private static func json(_ args: [String]) -> [String: Any]? {
        command(args).flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
    }

    /// Rex keeps the session it is showing in its own settings. Not documented, hence the check in `press`.
    private static func savedFrontSession() -> String? {
        CFPreferencesAppSynchronize(app as CFString)
        guard let data = CFPreferencesCopyAppValue("Workspace.lastFocusedSession" as CFString, app as CFString) as? Data,
              let saved = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return saved["sessionID"] as? String
    }

    private static func runCLI(_ args: [String]) -> Data? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: NSHomeDirectory()
            + "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex")
        p.arguments = args + ["--autostart=false", "--timeout", "500ms"]
        p.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        p.standardInput = FileHandle.nullDevice
        let ended = DispatchSemaphore(value: 0)     // waitUntilExit is slow on the main thread, and runs other events there
        p.terminationHandler = { _ in ended.signal() }
        guard (try? p.run()) != nil else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        ended.wait()
        return p.terminationStatus == 0 ? data : nil
    }
}
