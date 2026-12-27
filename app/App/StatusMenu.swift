import AppKit
import Observation

/// Menüleisten-Eintrag mit nativem Menü. Das Menü wird nur beim Öffnen aufgebaut; solange es
/// offen ist, ändern sich nur die Texte der Infozeilen, damit Untermenüs offen bleiben.
@MainActor
final class StatusMenu: NSObject, NSMenuDelegate {
    private let model: AppModel
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private var infoItems: [NSMenuItem] = []
    private var timer: Timer?

    init(model: AppModel) {
        self.model = model
        super.init()
        menu.delegate = self
        item.menu = menu
        updateTitle()
    }

    private func updateTitle() {
        withObservationTracking {
            item.button?.title = model.menuTitle
        } onChange: { [weak self] in
            Task { @MainActor in self?.updateTitle() }
        }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Ein offenes Menü nie neu aufbauen.
        guard timer == nil else { return }
        menu.removeAllItems()

        infoItems = infoLines().map { NSMenuItem(title: $0, action: nil, keyEquivalent: "") }
        infoItems.forEach(menu.addItem)
        menu.addItem(.separator())

        menu.addItem(submenu("Quelle", SourceRegistry.all.map { ($0.id, $0.name) },
                             selected: model.source.id, action: #selector(selectSource)))
        if model.state.metrics.count > 1 {
            menu.addItem(submenu("Zeiger zeigt", model.state.metrics.map { ($0.id, $0.label) },
                                 selected: model.metric?.id, action: #selector(selectMetric)))
        }
        if model.source.isPolled {
            menu.addItem(entry("Jetzt abfragen", #selector(refresh)))
        }
        menu.addItem(.separator())
        menu.addItem(entry("Einstellungen …", #selector(openSettings), key: ","))
        menu.addItem(entry("Beenden", #selector(quit), key: "q"))
    }

    func menuWillOpen(_ menu: NSMenu) {
        // `.common`, damit der Takt auch läuft, während das Menü offen ist.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.updateInfo() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func menuDidClose(_ menu: NSMenu) {
        timer?.invalidate()
        timer = nil
    }

    private func updateInfo() {
        // Ändert sich die Zahl der Zeilen, bleibt der Stand bis zum nächsten Öffnen.
        let lines = infoLines()
        guard lines.count == infoItems.count else { return }
        for (item, line) in zip(infoItems, lines) where item.title != line {
            item.title = line
        }
    }

    private func infoLines() -> [String] {
        var lines = model.state.metrics.map(line)
        if let error = model.state.error { lines.append("⚠️ \(error)") }
        if let next = model.nextFetch, model.source.isPolled {
            lines.append("Nächste Abfrage: \(next.formatted(date: .omitted, time: .shortened))")
        }
        lines.append(nanoText)
        return lines
    }

    private func line(_ metric: Metric) -> String {
        var text = "\(metric.label): \(metric.valueText)"
        if let reset = metric.resetsAt, reset > Date() {
            text += " – Reset in \(Schedule.remaining(until: reset, from: Date()))"
        }
        return text
    }

    private var nanoText: String {
        switch model.nanoState {
        case .disconnected: "Zeiger: nicht verbunden"
        case .searching: "Zeiger: wird gesucht …"
        case .notFound: "Zeiger: an keinem Port gefunden"
        case .connected: "Zeiger: verbunden"
        }
    }

    private func entry(_ title: String, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private func submenu(_ title: String, _ choices: [(id: String, label: String)],
                         selected: String?, action: Selector) -> NSMenuItem {
        let parent = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        parent.submenu = NSMenu()
        for choice in choices {
            let item = entry(choice.label, action)
            item.representedObject = choice.id
            item.state = choice.id == selected ? .on : .off
            parent.submenu?.addItem(item)
        }
        return parent
    }

    @objc private func selectSource(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { model.activeID = id }
    }

    @objc private func selectMetric(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { model.metricID = id }
    }

    @objc private func refresh() { model.refresh() }

    /// Das Einstellungsfenster gehört der SwiftUI-Szene; von AppKit aus öffnet man es
    /// über deren Eintrag im (unsichtbaren) App-Menü.
    @objc private func openSettings() {
        // Solange das Fenster offen ist, eine normale App: erreichbar über Cmd-Tab und Dock.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        guard let appMenu = NSApp.mainMenu?.items.first?.submenu,
              let index = appMenu.items.firstIndex(where: { $0.keyEquivalent == "," })
        else { return }
        appMenu.performActionForItem(at: index)
    }

    @objc private func quit() { NSApp.terminate(nil) }
}
