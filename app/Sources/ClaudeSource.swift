import Foundation

/// Claude-Abo-Limit. Liest den Login von Claude Code und erneuert Tokens nie selbst.
struct ClaudeSource: LimitSource {
    let id = "claude"
    let name = "Claude"
    let symbol = "sparkles"
    let defaultMetricID = "week"
    let activityName = "Claude Code"
    var activityDirectories: [URL] {
        [FileManager.default.homeDirectoryForCurrentUser.appending(path: ".claude/projects")]
    }

    let settingsSections = [SettingSection(
        title: "Zugang",
        footer: "Nutzt den Login von Claude Code. Ist er abgelaufen, erneuert Claude Code ihn selbst über /status. Der Ersatzweg schickt einen kurzen Prompt und verbraucht etwas Kontingent.",
        fields: [SettingField(key: "ping", label: "Ersatzweg mit Prompt erlauben", kind: .toggle(default: true))])]

    func fetch(_ settings: SourceSettings) async throws -> [Metric] {
        guard var token = await Self.token() else {
            throw SourceError.failed("Kein Claude-Code-Login im Schlüsselbund")
        }
        var (data, response) = try await Self.request(token)
        if response.statusCode == 401 {
            guard let fresh = await ClaudeTokenRefresh.run(
                replacing: token, allowPing: settings.flag("ping", default: true)) else {
                throw SourceError.failed("Token abgelaufen, Erneuern fehlgeschlagen")
            }
            token = fresh
            (data, response) = try await Self.request(token)
        }
        switch response.statusCode {
        case 200:
            let metrics = Self.parse(data)
            guard !metrics.isEmpty else { throw SourceError.failed("Unbekannte Antwort") }
            return metrics
        case 429:
            let header = response.value(forHTTPHeaderField: "Retry-After")
            throw SourceError.rateLimited(retryAfter: header.flatMap(TimeInterval.init))
        default:
            throw SourceError.failed("HTTP \(response.statusCode)")
        }
    }

    static func token() async -> String? {
        let result = await Subprocess.run(
            "/usr/bin/security",
            ["find-generic-password", "-s", "Claude Code-credentials", "-w"])
        guard result.status == 0,
              let json = try? JSONSerialization.jsonObject(with: result.output) as? [String: Any],
              let oauth = json["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty
        else { return nil }
        return token
    }

    private static func request(_ token: String) async throws -> (Data, HTTPURLResponse) {
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!,
                                 cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 30)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession(configuration: .ephemeral).data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw SourceError.failed("Keine HTTP-Antwort")
        }
        return (data, http)
    }

    static func parse(_ data: Data) -> [Metric] {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        let windows = [("five_hour", "session", "Session (5 h)"),
                       ("seven_day", "week", "Woche (7 Tage)"),
                       ("seven_day_opus", "opus", "Opus (7 Tage)"),
                       ("seven_day_sonnet", "sonnet", "Sonnet (7 Tage)")]
        return windows.compactMap { key, id, label in
            guard let block = json[key] as? [String: Any],
                  let value = block["utilization"] as? Double else { return nil }
            return Metric(id: id, label: label, value: value,
                          resetsAt: (block["resets_at"] as? String).flatMap(date))
        }
    }

    static func date(_ text: String) -> Date? {
        // Der Server liefert Mikrosekunden, die für uns keine Rolle spielen.
        let plain = text.replacing(/\.\d+/, with: "")
        return ISO8601DateFormatter().date(from: plain)
    }
}
