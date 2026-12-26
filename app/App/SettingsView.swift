import SwiftUI

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            Tab("Zeiger", systemImage: "gauge.with.needle") {
                NeedleSettingsView(model: model)
            }
            Tab("Datenquellen", systemImage: "square.stack.3d.up") {
                SourceListView(model: model)
            }
        }
        .frame(width: 620, height: 440)
        .onAppear { NSApp.activate() }
    }
}

/// Was für alle Quellen gilt.
private struct NeedleSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Anzeige") {
                Picker("Datenquelle", selection: $model.activeID) {
                    ForEach(SourceRegistry.all, id: \.id) { Text($0.name).tag($0.id) }
                }
            }
            Section("Gerät") {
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
        }
        .formStyle(.grouped)
    }

    private var ports: [String] {
        var ports = Nano.availablePorts()
        if !model.port.isEmpty, !ports.contains(model.port) { ports.append(model.port) }
        return ports
    }
}

/// Links die Quellen, rechts die Einstellungen der ausgewählten.
private struct SourceListView: View {
    let model: AppModel
    @State private var selected: String

    init(model: AppModel) {
        self.model = model
        _selected = State(initialValue: model.activeID)
    }

    var body: some View {
        HStack(spacing: 0) {
            List(SourceRegistry.all, id: \.id, selection: $selected) { source in
                HStack {
                    Text(source.name)
                    Spacer()
                    if source.id == model.activeID {
                        Image(systemName: "checkmark").accessibilityLabel("aktiv")
                    }
                }
            }
            .frame(width: 170)
            Divider()
            if let source = SourceRegistry.all.first(where: { $0.id == selected }) {
                SourceSettingsView(model: model, source: source).id(source.id)
            }
        }
    }
}

/// Gemeinsame Abschnitte plus die, die die Quelle selbst mitbringt.
private struct SourceSettingsView: View {
    let model: AppModel
    let source: any DataSource

    var body: some View {
        let state = model.state(of: source)
        Form {
            Section {
                LabeledContent("Zeiger") {
                    if source.id == model.activeID {
                        Text("zeigt diese Quelle")
                    } else {
                        Button("Diese Quelle anzeigen") { model.activeID = source.id }
                    }
                }
                if state.metrics.count > 1 {
                    Picker("Wert", selection: Binding(
                        get: { model.metricID(of: source) },
                        set: { model.setMetricID($0, of: source) })
                    ) {
                        ForEach(state.metrics) { Text($0.label).tag($0.id) }
                    }
                }
                if let error = state.error {
                    Text("⚠️ \(error)")
                }
            }
            if source.isPolled {
                Section("Abfrage") {
                    Picker("Takt", selection: Binding(
                        get: { model.interval(of: source) },
                        set: { model.setInterval($0, of: source) })
                    ) {
                        Text("Automatisch").tag(0.0)
                        ForEach(intervals, id: \.self) {
                            Text("alle \($0) Minuten").tag(Double($0 * 60))
                        }
                    }
                }
            }
            ForEach(source.settingsSections) { section in
                Section {
                    ForEach(section.fields) { field($0) }
                } header: {
                    Text(section.title)
                } footer: {
                    if let footer = section.footer {
                        Text(footer).font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var intervals: [Int] {
        [1, 2, 5, 10, 15, 30].filter { Double($0 * 60) >= source.minimumInterval }
    }

    private func binding(_ key: String) -> Binding<String?> {
        Binding(get: { model.setting(key, of: source) },
                set: { model.setSetting(key, $0 ?? "", of: source) })
    }

    @ViewBuilder
    private func field(_ field: SettingField) -> some View {
        let value = binding(field.key)
        switch field.kind {
        case .slider(let range, let fallback):
            Slider(value: Binding(
                get: { value.wrappedValue.flatMap(Double.init) ?? fallback },
                set: { value.wrappedValue = String($0.rounded()) }
            ), in: range) { Text(field.label) }
        case .toggle(let fallback):
            Toggle(field.label, isOn: Binding(
                get: { value.wrappedValue.flatMap(Bool.init) ?? fallback },
                set: { value.wrappedValue = String($0) }))
        case .text:
            TextField(field.label, text: Binding(
                get: { value.wrappedValue ?? "" },
                set: { value.wrappedValue = $0 }))
        }
    }
}
