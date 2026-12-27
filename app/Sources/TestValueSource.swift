import Foundation

/// Fester Wert zum Ausprobieren und Kalibrieren; zugleich die kleinste Vorlage für neue Quellen.
struct TestValueSource: DataSource {
    let id = "test"
    let name = "Testwert"
    let symbol = "slider.horizontal.3"
    let defaultMetricID = "value"
    let intervalOptions: [TimeInterval] = []
    let settingsSections = [SettingSection(
        title: "Testwert",
        footer: "Der Zeiger folgt dem Regler sofort.",
        fields: [SettingField(key: "value", label: "Wert (%)", kind: .slider(0...100, default: 50))])]

    func fetch(_ settings: SourceSettings) async throws -> [Metric] {
        [Metric(id: "value", label: "Testwert", value: settings.number("value", default: 50))]
    }
}
