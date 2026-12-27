import SwiftUI

struct SettingsView: View {
    let model: AppModel
    @State private var selected: Page? = .needle

    private enum Page: Hashable {
        case needle, source(String)
    }

    var body: some View {
        NavigationSplitView {
            List(selection: $selected) {
                Label("Zeiger", systemImage: "gauge.with.needle").tag(Page.needle)
                Section("Datenquellen") {
                    ForEach(SourceRegistry.all, id: \.id) { source in
                        Label(source.name, systemImage: source.symbol)
                            .badge(source.id == model.activeID ? Text("aktiv") : nil)
                            .tag(Page.source(source.id))
                    }
                }
            }
            .navigationSplitViewColumnWidth(200)
            .toolbar(removing: .sidebarToggle)
        } detail: {
            if case .source(let id) = selected,
               let source = SourceRegistry.all.first(where: { $0.id == id }) {
                SourceSettingsView(model: model, source: source)
                    .id(id)
                    .navigationTitle(source.name)
            } else {
                NeedleSettingsView(model: model)
                    .navigationTitle("Zeiger")
            }
        }
        .frame(width: 680, height: 460)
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
                if choices.count > 1 {
                    Picker("Wert", selection: Binding(
                        get: { model.metricID(of: source) },
                        set: { model.setMetricID($0, of: source) })
                    ) {
                        ForEach(choices, id: \.id) { Text($0.label).tag($0.id) }
                    }
                }
                if let error = state.error {
                    Label(error, systemImage: "exclamationmark.triangle")
                }
            }
            if !source.intervalOptions.isEmpty {
                Section(source.isPolled ? "Abfrage" : "Aktualisierung") {
                    Picker("Takt", selection: Binding(
                        // Wo „Automatisch“ fest ist, steht dort gleich die Zeit.
                        get: {
                            let value = model.interval(of: source)
                            return value == 0 ? source.automaticInterval ?? 0 : value
                        },
                        set: { model.setInterval($0, of: source) })
                    ) {
                        // Nur abgefragte Dienste ändern den Takt je nach Aktivität.
                        if source.automaticInterval == nil {
                            Text("Automatisch").tag(0.0)
                        }
                        ForEach(source.intervalOptions, id: \.self) {
                            Text(intervalText($0)).tag($0)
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

    private var choices: [(id: String, label: String)] {
        source.metricChoices.isEmpty
            ? model.state(of: source).metrics.map { ($0.id, $0.label) }
            : source.metricChoices
    }

    private func intervalText(_ seconds: TimeInterval) -> String {
        seconds >= 60 ? "\(Int(seconds / 60)) min" : "\(Int(seconds)) s"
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
        case .number(let fallback):
            TextField(field.label, text: Binding(
                get: { value.wrappedValue ?? String(Int(fallback)) },
                set: { value.wrappedValue = $0 }))
        case .text:
            TextField(field.label, text: Binding(
                get: { value.wrappedValue ?? "" },
                set: { value.wrappedValue = $0 }))
        }
    }
}
