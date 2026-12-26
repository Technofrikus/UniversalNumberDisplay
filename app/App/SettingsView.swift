import SwiftUI

struct SettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Zeiger") {
                Picker("Anschluss", selection: $model.port) {
                    Text("Automatisch").tag("")
                    ForEach(ports, id: \.self) { Text($0.replacing("/dev/cu.", with: "")).tag($0) }
                }
                Picker("Glättung", selection: $model.smoothing) {
                    Text("Sehr ruhig").tag(450)
                    Text("Mittel").tag(300)
                    Text("Schnell").tag(200)
                }
            }
            Section("Datenquelle") {
                Picker("Quelle", selection: $model.activeID) {
                    ForEach(SourceRegistry.all, id: \.id) { Text($0.name).tag($0.id) }
                }
                if model.state.metrics.count > 1 {
                    Picker("Zeiger zeigt", selection: $model.metricID) {
                        ForEach(model.state.metrics) { Text($0.label).tag($0.id) }
                    }
                }
                if model.source.minimumInterval >= 60 {
                    Picker("Abfrage", selection: $model.interval) {
                        Text("Automatisch").tag(0.0)
                        ForEach([5, 10, 15, 30], id: \.self) {
                            Text("alle \($0) Minuten").tag(Double($0 * 60))
                        }
                    }
                }
                ForEach(model.source.settingsFields) { field($0) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { NSApp.activate() }
    }

    private var ports: [String] {
        var ports = Nano.availablePorts()
        if !model.port.isEmpty, !ports.contains(model.port) { ports.append(model.port) }
        return ports
    }

    @ViewBuilder
    private func field(_ field: SettingField) -> some View {
        switch field.kind {
        case .slider(let range):
            Slider(value: Binding(
                get: { model.setting(field.key).flatMap(Double.init) ?? (range.lowerBound + range.upperBound) / 2 },
                set: { model.setSetting(field.key, String($0.rounded())) }
            ), in: range) { Text(field.label) }
        case .text:
            TextField(field.label, text: Binding(
                get: { model.setting(field.key) ?? "" },
                set: { model.setSetting(field.key, $0) }))
        }
    }
}
