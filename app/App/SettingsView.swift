import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let model: AppModel

    var body: some View {
        TabView {
            Tab("Anzeige", systemImage: "gauge.with.needle") { DisplaySettingsView(model: model) }
            Tab("Gerät", systemImage: "cable.connector") { DeviceSettingsView(model: model) }
            Tab("Allgemein", systemImage: "gearshape") { GeneralSettingsView() }
        }
        .frame(width: 520, height: 500)
        .onAppear { NSApp.activate() }
    }
}

/// Was der Zeiger zeigt, samt allen Einstellungen der gewählten Quelle.
private struct DisplaySettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        let source = model.source
        Form {
            Section { current }
            Section {
                Picker("Datenquelle", selection: $model.activeID) {
                    ForEach(SourceRegistry.all, id: \.id) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
                }
                if let error = model.state.error { ErrorLabel(text: error) }
                if !choices.isEmpty {
                    Picker("Wert", selection: Binding(get: { metricID }, set: { model.metricID = $0 })) {
                        ForEach(choices, id: \.id) { Text($0.label).tag($0.id) }
                    }
                }
                intervalPicker(source)
                if source.isPolled {
                    LabeledContent("Letzte Abfrage") {
                        Text(model.state.lastFetch.map(timeText) ?? "noch keine")
                        Button("Jetzt abfragen") { model.refresh() }
                            .disabled(model.isFetching(source))
                    }
                }
            } footer: {
                if source.automaticInterval == nil {
                    Footer(text: "Automatisch: alle \(intervalText(Schedule.activeInterval)), solange du mit \(source.activityName) arbeitest, sonst alle \(intervalText(Schedule.idleInterval)).")
                }
            }
            SettingSectionsView(model: model, source: source, metricID: metricID)
                .id(source.id)
        }
        .formStyle(.grouped)
    }

    private var current: some View {
        let percent = model.testValue ?? model.metric?.percent ?? 0
        return HStack(spacing: 14) {
            Gauge(value: percent, in: 0...100) {
                EmptyView()
            } currentValueLabel: {
                Text("\(Int(percent.rounded()))")
            }
            .gaugeStyle(.accessoryCircular)
            .tint(.accentColor)
            .accessibilityLabel("Zeiger")
            .accessibilityValue("\(Int(percent.rounded())) Prozent")
            VStack(alignment: .leading, spacing: 2) {
                if model.testValue != nil {
                    Text("Testwert").font(.headline)
                    Text("Wird unter „Gerät“ eingestellt").foregroundStyle(.secondary)
                } else {
                    Text([model.source.name, model.metric?.label].compactMap(\.self)
                        .joined(separator: " · ")).font(.headline)
                    Text(model.metric?.detailText ?? "Noch keine Werte").foregroundStyle(.secondary)
                }
            }
            .monospacedDigit()
        }
        .padding(.vertical, 4)
    }

    /// Der tatsächlich gezeigte Wert; nicht jeder Tarif kennt den zuletzt gewählten.
    private var metricID: String { model.metric?.id ?? model.metricID }

    private var choices: [(id: String, label: String)] {
        model.source.metricChoices.isEmpty
            ? model.state.metrics.map { ($0.id, $0.label) }
            : model.source.metricChoices
    }

    private func intervalPicker(_ source: any DataSource) -> some View {
        Picker("Intervall", selection: Binding(
            // Wo „Automatisch“ fest ist, steht dort gleich die Zeit.
            get: {
                let value = model.interval(of: source)
                return value == 0 ? source.automaticInterval ?? 0 : value
            },
            set: { model.setInterval($0, of: source) })
        ) {
            // Nur abgefragte Dienste ändern das Intervall je nach Aktivität.
            if source.automaticInterval == nil {
                Text("Automatisch").tag(0.0)
            }
            ForEach(source.intervalOptions, id: \.self) {
                Text(intervalText($0)).tag($0)
            }
        }
    }

    private func timeText(_ date: Date) -> String {
        let today = Calendar.current.isDateInToday(date)
        return date.formatted(date: today ? .omitted : .numeric, time: .shortened)
    }

    private func intervalText(_ seconds: TimeInterval) -> String {
        seconds >= 60 ? "\(Int(seconds / 60)) min" : "\(Int(seconds)) s"
    }
}

/// Verbindung und Verhalten des Zeigers.
private struct DeviceSettingsView: View {
    @Bindable var model: AppModel

    var body: some View {
        Form {
            Section("Verbindung") {
                LabeledContent("Status") {
                    if case .connected(let port) = model.nanoState {
                        Text("\(model.nanoState.text) · \(name(of: port))")
                    } else {
                        Text(model.nanoState.text)
                    }
                    Button("Neu suchen") { model.reconnect() }
                }
                Picker("Anschluss", selection: $model.port) {
                    Text("Automatisch").tag("")
                    ForEach(ports, id: \.self) { Text(name(of: $0)).tag($0) }
                }
            }
            Section("Bewegung") {
                Picker("Glättung", selection: $model.smoothing) {
                    Text("Sehr ruhig").tag(450)
                    Text("Mittel").tag(300)
                    Text("Schnell").tag(200)
                }
            }
            Section {
                Toggle("Testwert anzeigen", isOn: Binding(
                    get: { model.testValue != nil },
                    set: { model.testValue = $0 ? 50 : nil }))
                if let value = model.testValue {
                    LabeledContent("Wert") {
                        Slider(value: Binding(get: { value }, set: { model.testValue = $0.rounded() }),
                               in: 0...100) { Text("Testwert") }
                            .labelsHidden()
                        Text("\(Int(value)) %")
                            .monospacedDigit()
                            .frame(width: 44, alignment: .trailing)
                    }
                }
            } header: {
                Text("Zeiger prüfen")
            } footer: {
                Footer(text: "Endet beim Schließen des Fensters. Danach zeigt der Zeiger wieder die gewählte Quelle.")
            }
        }
        .formStyle(.grouped)
    }

    private func name(of port: String) -> String { port.replacing("/dev/cu.", with: "") }

    private var ports: [String] {
        var ports = Nano.availablePorts()
        if !model.port.isEmpty, !ports.contains(model.port) { ports.append(model.port) }
        return ports
    }
}

private struct GeneralSettingsView: View {
    @State private var status = SMAppService.mainApp.status
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                Toggle("Beim Anmelden öffnen", isOn: Binding(
                    get: { status == .enabled || status == .requiresApproval }, set: setLogin))
                if status == .requiresApproval {
                    LabeledContent("In den Systemeinstellungen noch nicht erlaubt") {
                        Button("Öffnen …") { SMAppService.openSystemSettingsLoginItems() }
                    }
                }
                if let error { ErrorLabel(text: error) }
            }
            Section {
                LabeledContent("Version", value: Bundle.main.object(
                    forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "–")
            }
        }
        .formStyle(.grouped)
        // Der Eintrag lässt sich auch in den Systemeinstellungen ändern.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            status = SMAppService.mainApp.status
        }
    }

    private func setLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
        status = SMAppService.mainApp.status
    }
}

/// Die Abschnitte, die eine Quelle selbst mitbringt, beschränkt auf Felder, die zum Wert passen.
private struct SettingSectionsView: View {
    let model: AppModel
    let source: any DataSource
    let metricID: String

    var body: some View {
        ForEach(source.settingsSections) { section in
            let fields = section.fields.filter { $0.metrics.isEmpty || $0.metrics.contains(metricID) }
            if !fields.isEmpty {
                Section {
                    ForEach(fields) { SettingFieldView(field: $0, value: binding($0.key)) }
                } header: {
                    Text(section.title)
                } footer: {
                    if let footer = section.footer { Footer(text: footer) }
                }
            }
        }
    }

    private func binding(_ key: String) -> Binding<String?> {
        Binding(get: { model.setting(key, of: source) },
                set: { model.setSetting(key, $0 ?? "", of: source) })
    }
}

private struct SettingFieldView: View {
    let field: SettingField
    @Binding var value: String?
    @State private var choosingFile = false

    var body: some View {
        switch field.kind {
        case .toggle(let fallback):
            Toggle(field.label, isOn: Binding(
                get: { value.flatMap(Bool.init) ?? fallback },
                set: { value = String($0) }))
        case .number(let fallback, let unit):
            LabeledContent(field.label) {
                TextField(field.label, text: Binding(
                    get: { value ?? String(Int(fallback)) }, set: { value = $0 }))
                    .labelsHidden()
                    .multilineTextAlignment(.trailing)
                    .frame(width: 80)
                Text(unit)
            }
        case .file:
            LabeledContent {
                TextField(field.label, text: Binding(get: { value ?? "" }, set: { value = $0 }),
                          prompt: Text("Automatisch suchen"))
                    .labelsHidden()
                Button("Auswählen …") { choosingFile = true }.fixedSize()
            } label: {
                Text(field.label).fixedSize()
            }
            .fileImporter(isPresented: $choosingFile, allowedContentTypes: [.item]) { result in
                if case .success(let url) = result { value = url.path(percentEncoded: false) }
            }
        }
    }
}

private struct ErrorLabel: View {
    let text: String

    var body: some View {
        Label {
            Text(text)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(.orange)
        }
    }
}

private struct Footer: View {
    let text: String

    var body: some View {
        Text(text).font(.footnote).foregroundStyle(.secondary)
    }
}
