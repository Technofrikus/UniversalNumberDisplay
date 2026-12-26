import SwiftUI

struct MenuView: View {
    @Bindable var model: AppModel

    var body: some View {
        ForEach(model.state.metrics) { metric in
            Text(line(metric))
        }
        if let error = model.state.error {
            Text("⚠️ \(error)")
        }
        if let next = model.nextFetch, model.source.minimumInterval >= 60 {
            Text("Nächste Abfrage: \(next.formatted(date: .omitted, time: .shortened))")
        }
        Text(nanoText)
        Divider()
        Picker("Quelle", selection: $model.activeID) {
            ForEach(SourceRegistry.all, id: \.id) { Text($0.name).tag($0.id) }
        }
        if model.state.metrics.count > 1 {
            Picker("Zeiger zeigt", selection: $model.metricID) {
                ForEach(model.state.metrics) { Text($0.label).tag($0.id) }
            }
        }
        Button("Jetzt abfragen") { model.refresh() }
        Divider()
        SettingsLink { Text("Einstellungen …") }
        Button("Beenden") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    private func line(_ metric: Metric) -> String {
        var text = "\(metric.label): \(Int(metric.percent.rounded())) %"
        if let reset = metric.resetsAt, reset > Date() {
            text += " – zurück \(reset.formatted(.relative(presentation: .numeric)))"
        }
        return text
    }

    private var nanoText: String {
        switch model.nanoState {
        case .disconnected: "Zeiger: nicht verbunden"
        case .needsPort: "Zeiger: Port in den Einstellungen wählen"
        case .connected: "Zeiger: verbunden"
        }
    }
}
