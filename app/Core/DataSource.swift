import Foundation

/// Ein Messwert einer Datenquelle. `range` entspricht 0–100 % am Zeiger.
struct Metric: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let label: String
    let value: Double
    var range: ClosedRange<Double> = 0...100
    var resetsAt: Date? = nil
    var unit = "%"
    /// Drei Dekaden bis zum Höchstwert, damit kleine Werte sichtbar bleiben.
    var logarithmic = false

    var percent: Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0, value.isFinite else { return 0 }
        var share = (value - range.lowerBound) / span
        if logarithmic { share = share > 0 ? 1 + log10(share) / 3 : 0 }
        return min(max(share * 100, 0), 100)
    }

    var valueText: String {
        let digits = abs(value) < 10 && unit != "%" ? 1 : 0
        let number = value.formatted(.number.precision(.fractionLength(0...digits)))
        return unit == "%" ? "\(number) %" : "\(number) \(unit)"
    }

    /// Wert und, falls bekannt, die Zeit bis zum Zurücksetzen.
    var detailText: String {
        guard let resetsAt, resetsAt > Date() else { return valueText }
        return "\(valueText) – Reset in \(Schedule.remaining(until: resetsAt, from: Date()))"
    }
}

/// Abo-Limits eines Dienstes: in der Menüleiste stehen die ersten beiden Fenster.
protocol LimitSource: DataSource {}

extension LimitSource {
    var minimumInterval: TimeInterval { 5 * 60 }
    var automaticInterval: TimeInterval? { nil }
    var intervalOptions: [TimeInterval] { [5 * 60, 10 * 60, 15 * 60, 30 * 60] }
    func menuTitle(_ metrics: [Metric], selected: Metric) -> String {
        metrics.prefix(2).map { "\(Int($0.percent.rounded()))%" }.joined(separator: "/")
    }
}

/// Beschreibt ein Feld der Einstellungen einer Quelle.
struct SettingField: Identifiable, Sendable {
    enum Kind: Sendable {
        case toggle(default: Bool)
        case number(default: Double, unit: String)
        /// Pfad zu einem Programm; leer heißt automatisch suchen.
        case file
    }
    let key: String
    let label: String
    let kind: Kind
    /// Messwerte, für die das Feld gilt; leer heißt für alle.
    var metrics: Set<String> = []
    var id: String { key }
}

/// Ein Abschnitt der Einstellungen; jede Quelle bringt ihre eigenen mit.
struct SettingSection: Identifiable, Sendable {
    let title: String
    var footer: String? = nil
    let fields: [SettingField]
    var id: String { title }
}

/// Einstellungen einer Quelle, getrennt je Quelle gespeichert.
struct SourceSettings: Sendable {
    var values: [String: String] = [:]

    func number(_ key: String, default fallback: Double) -> Double {
        values[key].flatMap { Double($0.replacing(",", with: ".")) } ?? fallback
    }

    func flag(_ key: String, default fallback: Bool) -> Bool {
        values[key].flatMap(Bool.init) ?? fallback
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
    /// SF Symbol für die Auswahl in den Einstellungen.
    var symbol: String { get }
    var defaultMetricID: String { get }
    var settingsSections: [SettingSection] { get }
    /// Werte, zwischen denen man für den Zeiger wählen kann, falls sie schon vorab feststehen.
    var metricChoices: [(id: String, label: String)] { get }
    /// Kürzester erlaubter Abstand zwischen automatischen Abfragen.
    var minimumInterval: TimeInterval { get }
    /// Intervall bei „Automatisch“; `nil` richtet sich danach, ob gerade gearbeitet wird.
    var automaticInterval: TimeInterval? { get }
    /// Wählbare Intervalle in Sekunden.
    var intervalOptions: [TimeInterval] { get }
    func menuTitle(_ metrics: [Metric], selected: Metric) -> String
    /// Breitester üblicher Text: So viel Platz bleibt in der Menüleiste reserviert, damit sich
    /// bei laufend wechselnden Werten nichts verschiebt. `nil`: Breite folgt dem Text.
    func widestMenuTitle(selected: Metric) -> String?
    /// Ordner, deren Änderungen bedeuten, dass gerade gearbeitet wird.
    var activityDirectories: [URL] { get }
    /// Programm, das in diese Ordner schreibt.
    var activityName: String { get }
    func fetch(_ settings: SourceSettings) async throws -> [Metric]
}

extension DataSource {
    var settingsSections: [SettingSection] { [] }
    var metricChoices: [(id: String, label: String)] { [] }
    var minimumInterval: TimeInterval { 1 }
    var automaticInterval: TimeInterval? { 2 }
    var intervalOptions: [TimeInterval] { [1, 2, 5, 10] }
    func menuTitle(_ metrics: [Metric], selected: Metric) -> String { selected.valueText }
    func widestMenuTitle(selected: Metric) -> String? { nil }
    /// Abgefragte Quellen (Dienste im Netz) haben Wartezeiten und einen Cache; die anderen laufen live.
    var isPolled: Bool { minimumInterval >= 60 }
    var activityDirectories: [URL] { [] }
    var activityName: String { name }
}
