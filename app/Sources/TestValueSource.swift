import Foundation

/// Fester Wert zum Ausprobieren und Kalibrieren; zugleich die kleinste Vorlage für neue Quellen.
struct TestValueSource: DataSource {
    let id = "test"
    let name = "Testwert"
    let defaultMetricID = "value"
    let settingsFields = [SettingField(key: "value", label: "Wert (%)", kind: .slider(0...100))]

    func fetch(_ settings: SourceSettings) async throws -> [Metric] {
        [Metric(id: "value", label: "Testwert", value: settings.number("value", default: 50))]
    }
}
