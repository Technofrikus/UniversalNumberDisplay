import Foundation

/// Ein Messwert einer Datenquelle. `range` entspricht 0–100 % am Zeiger.
struct Metric: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let value: Double
    var range: ClosedRange<Double> = 0...100
    var resetsAt: Date? = nil

    var percent: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0, value.isFinite else { return 0 }
        return min(max((value - range.lowerBound) / span * 100, 0), 100)
    }
}

/// Beschreibt ein Feld der Einstellungsseite einer Quelle.
struct SettingField: Identifiable, Sendable {
    enum Kind: Sendable { case slider(ClosedRange<Double>), text }
    let key: String
    let label: String
    let kind: Kind
    var id: String { key }
}

/// Einstellungen einer Quelle, getrennt je Quelle gespeichert.
struct SourceSettings: Sendable {
    var values: [String: String] = [:]

    func number(_ key: String, default fallback: Double) -> Double {
        values[key].flatMap(Double.init) ?? fallback
    }
}

enum SourceError: Error, Equatable {
    case rateLimited(retryAfter: TimeInterval?)
    case failed(String)
}

/// Eine Datenquelle. Neue Quelle: Datei in `Sources/` anlegen und in `SourceRegistry` eintragen.
protocol DataSource: Sendable {
    var id: String { get }
    var name: String { get }
    var defaultMetricID: String { get }
    var settingsFields: [SettingField] { get }
    /// Kürzester erlaubter Abstand zwischen automatischen Abfragen.
    var minimumInterval: TimeInterval { get }
    /// Ordner, deren Änderungen bedeuten, dass gerade gearbeitet wird.
    var activityDirectories: [URL] { get }
    func fetch(_ settings: SourceSettings) async throws -> [Metric]
}

extension DataSource {
    var settingsFields: [SettingField] { [] }
    var minimumInterval: TimeInterval { 1 }
    var activityDirectories: [URL] { [] }
}
