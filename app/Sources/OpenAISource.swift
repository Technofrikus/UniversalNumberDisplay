import Foundation

/// OpenAI-Abo-Limit (Codex). Fragt das Codex-Programm, das seinen Login selbst verwaltet und erneuert;
/// die App liest keine Tokens.
struct OpenAISource: LimitSource {
    let id = "openai"
    let name = "OpenAI"
    let symbol = "bubble.left.and.text.bubble.right"
    let defaultMetricID = "week"
    let activityName = "Codex"
    var activityDirectories: [URL] {
        [FileManager.default.homeDirectoryForCurrentUser.appending(path: ".codex/sessions")]
    }
    let settingsSections = [SettingSection(
        title: "Zugang",
        footer: "Nutzt das Codex-Programm aus der ChatGPT-App oder eine eigene Installation. Anmelden im Terminal mit „codex login“.",
        fields: [SettingField(key: "path", label: "Codex-Programm", kind: .file)])]

    private static let candidates = [
        "/Applications/ChatGPT.app/Contents/Resources/codex-cli/bin/codex",
        "/opt/homebrew/bin/codex",
        "/usr/local/bin/codex",
    ]

    func fetch(_ settings: SourceSettings) async throws -> [Metric] {
        let custom = settings.values["path"] ?? ""
        let paths = custom.isEmpty ? Self.candidates : [custom]
        guard let codex = paths.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            throw SourceError.failed("codex nicht gefunden")
        }
        guard let reply = await Self.ask(codex) else {
            throw SourceError.failed("codex antwortet nicht")
        }
        return try Self.parse(reply)
    }

    static func parse(_ reply: Data) throws -> [Metric] {
        let json = try? JSONSerialization.jsonObject(with: reply) as? [String: Any]
        if let error = json?["error"] as? [String: Any] {
            let message = error["message"] as? String ?? ""
            if message.contains("401") { throw SourceError.failed("Login abgelaufen: „codex login“ ausführen") }
            if message.contains("429") { throw SourceError.rateLimited(retryAfter: nil) }
            throw SourceError.failed(String(message.prefix(80)))
        }
        let limits = (json?["result"] as? [String: Any])?["rateLimits"] as? [String: Any]
        let metrics = ["primary", "secondary"].compactMap { key -> Metric? in
            guard let window = limits?[key] as? [String: Any],
                  let used = window["usedPercent"] as? Double else { return nil }
            // Die Fensterlänge entscheidet, nicht die Position in der Antwort.
            let minutes = window["windowDurationMins"] as? Double ?? (key == "primary" ? 300 : 10080)
            let (id, label) = Self.window(minutes)
            return Metric(id: id, label: label,
                          value: used,
                          resetsAt: (window["resetsAt"] as? Double).map(Date.init(timeIntervalSince1970:)))
        }
        guard !metrics.isEmpty else { throw SourceError.failed("Keine Limits für dieses Konto") }
        return metrics
    }

    private static func window(_ minutes: Double) -> (id: String, label: String) {
        let days = Int(minutes / 1440)
        if minutes <= 1440 { return ("session", "Session (\(Int(minutes / 60)) h)") }
        // Im kostenlosen Tarif gibt es nur ein Fenster über 30 Tage.
        return days < 28 ? ("week", "Woche (\(days) Tage)") : ("month", "Monat (\(days) Tage)")
    }

    /// Startet `codex app-server`, meldet sich an und liefert die Antwortzeile zu den Limits.
    private static func ask(_ codex: String) async -> Data? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                let process = Process()
                let input = Pipe(), output = Pipe()
                process.executableURL = URL(fileURLWithPath: codex)
                process.arguments = ["-s", "read-only", "-a", "never", "app-server"]
                process.environment = Subprocess.environment
                process.standardInput = input
                process.standardOutput = output
                process.standardError = FileHandle.nullDevice
                do { try process.run() } catch { return continuation.resume(returning: nil) }
                let watchdog = DispatchWorkItem { process.terminate() }
                DispatchQueue.global().asyncAfter(deadline: .now() + 30, execute: watchdog)
                defer {
                    watchdog.cancel()
                    process.terminate()
                }
                func send(_ line: String) {
                    try? input.fileHandleForWriting.write(contentsOf: Data((line + "\n").utf8))
                }
                send(#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"UniversalNumberDisplay","version":"0.1"}}}"#)

                var buffer = Data()
                while true {
                    let chunk = output.fileHandleForReading.availableData
                    if chunk.isEmpty { return continuation.resume(returning: nil) }
                    buffer.append(chunk)
                    while let end = buffer.firstIndex(of: 10) {
                        let line = Data(buffer[buffer.startIndex..<end])
                        buffer = Data(buffer[buffer.index(after: end)...])
                        let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any]
                        switch message?["id"] as? Int {
                        case 1:
                            send(#"{"method":"initialized"}"#)
                            send(#"{"id":2,"method":"account/rateLimits/read"}"#)
                        case 2:
                            return continuation.resume(returning: line)
                        default:
                            break
                        }
                    }
                }
            }
        }
    }
}
