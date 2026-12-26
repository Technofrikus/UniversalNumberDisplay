import Foundation

/// Regeln, wann eine Quelle wieder abgefragt wird.
enum Schedule {
    static let activeInterval: TimeInterval = 5 * 60
    static let idleInterval: TimeInterval = 20 * 60
    static let activityWindow: TimeInterval = 10 * 60

    /// `fixed == 0` bedeutet „Automatisch“.
    static func interval(fixed: TimeInterval, minimum: TimeInterval,
                         lastActivity: Date?, now: Date) -> TimeInterval {
        if fixed > 0 { return max(fixed, minimum) }
        guard let lastActivity else { return max(idleInterval, minimum) }
        let active = now.timeIntervalSince(lastActivity) < activityWindow
        return max(active ? activeInterval : idleInterval, minimum)
    }

    /// Nächste Abfrage: nach dem Intervall, früher bei einem Zurücksetzen, nie während einer Sperre.
    static func next(lastFetch: Date?, interval: TimeInterval, resets: [Date],
                     blockedUntil: Date?, now: Date) -> Date {
        var date = lastFetch.map { $0.addingTimeInterval(interval) } ?? now
        if let lastFetch {
            for reset in resets where reset > lastFetch {
                date = min(date, reset.addingTimeInterval(10))
            }
        }
        if let blockedUntil { date = max(date, blockedUntil) }
        return date
    }

    /// Wartezeit nach „429“: Angabe des Servers, sonst 5 Minuten mit Verdopplung bis 60.
    static func backoff(retryAfter: TimeInterval?, attempt: Int) -> TimeInterval {
        if let retryAfter, retryAfter > 0 { return retryAfter }
        return min(300 * pow(2, Double(max(attempt, 1) - 1)), 3600)
    }

    /// Restzeit wie im SwiftBar-Skript: „2d 5h“, „3h 12m“, „8m“.
    static func remaining(until date: Date, from now: Date) -> String {
        let minutes = max(Int(date.timeIntervalSince(now) / 60), 0)
        let (days, hours, rest) = (minutes / 1440, minutes / 60 % 24, minutes % 60)
        if days > 0 { return "\(days)d \(hours)h" }
        return hours > 0 ? "\(hours)h \(rest)m" : "\(rest)m"
    }

    static func latestModification(in directories: [URL]) -> Date? {
        var latest: Date?
        for directory in directories {
            let files = FileManager.default.enumerator(
                at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
            while let file = files?.nextObject() as? URL {
                guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate else { continue }
                if latest.map({ date > $0 }) ?? true { latest = date }
            }
        }
        return latest
    }
}
