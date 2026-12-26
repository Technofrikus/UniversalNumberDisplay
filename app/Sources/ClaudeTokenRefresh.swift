import Foundation

/// Lässt Claude Code seinen Token selbst erneuern: erst über `/status`, sonst mit einem kurzen Prompt.
enum ClaudeTokenRefresh {
    private static let flags = ["--settings", #"{"disableAllHooks":true}"#, "--strict-mcp-config"]

    static func run(replacing old: String, allowPing: Bool) async -> String? {
        guard let claude = binary else { return nil }
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appending(path: "UniversalNumberDisplay/claude")
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)

        await status(claude, in: directory)
        if let token = await ClaudeSource.token(), token != old { return token }

        guard allowPing else { return nil }
        _ = await Subprocess.run(claude, ["-p", "ping", "--model", "haiku"] + flags,
                                 directory: directory, timeout: 60)
        if let token = await ClaudeSource.token(), token != old { return token }
        return nil
    }

    static var binary: String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", "\(home)/.claude/local/claude"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// `/status` braucht eine interaktive Sitzung, also ein Pseudoterminal.
    private static func status(_ claude: String, in directory: URL) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            DispatchQueue.global().async {
                defer { continuation.resume() }
                var primary: Int32 = 0, secondary: Int32 = 0
                var size = winsize(ws_row: 40, ws_col: 120, ws_xpixel: 0, ws_ypixel: 0)
                guard openpty(&primary, &secondary, nil, nil, &size) == 0 else { return }
                let terminal = FileHandle(fileDescriptor: secondary, closeOnDealloc: true)
                defer { close(primary) }

                let process = Process()
                process.executableURL = URL(fileURLWithPath: claude)
                process.arguments = flags
                process.currentDirectoryURL = directory
                var environment = Subprocess.environment
                environment["TERM"] = "xterm-256color"
                process.environment = environment
                process.standardInput = terminal
                process.standardOutput = terminal
                process.standardError = terminal
                do { try process.run() } catch { return }
                defer {
                    process.terminate()
                    Thread.sleep(forTimeInterval: 0.5)
                    if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                }

                let start = read(primary, for: 6)
                // Eine Vertrauensfrage zum Ordner beantworten wir nicht automatisch.
                guard !start.lowercased().contains("trust") else { return }
                _ = "/status".withCString { write(primary, $0, strlen($0)) }
                _ = read(primary, for: 1)
                _ = write(primary, "\r", 1)
                _ = read(primary, for: 8)
            }
        }
    }

    /// Liest die Ausgabe mit, damit das Programm nicht am vollen Puffer hängen bleibt.
    private static func read(_ descriptor: Int32, for seconds: TimeInterval) -> String {
        var text = Data()
        let end = Date().addingTimeInterval(seconds)
        var buffer = [UInt8](repeating: 0, count: 4096)
        while Date() < end {
            var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&poller, 1, 100) > 0 else { continue }
            let count = Darwin.read(descriptor, &buffer, buffer.count)
            guard count > 0 else { break }
            text.append(contentsOf: buffer[0..<count])
        }
        return String(decoding: text, as: UTF8.self)
    }
}
