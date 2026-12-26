import AppKit
import Observation

/// Zustand einer Quelle, wird über Neustarts gemerkt.
struct SourceState: Codable {
    var metrics: [Metric] = []
    var lastFetch: Date?
    var blockedUntil: Date?
    var rateLimits = 0
    var error: String?
}

@MainActor @Observable
final class AppModel {
    static let shared = AppModel()

    private(set) var states: [String: SourceState] = [:]
    private(set) var nanoState = Nano.State.disconnected
    private(set) var nextFetch: Date?

    var activeID: String { didSet { defaults.set(activeID, forKey: "active"); changed() } }
    var smoothing: Int { didSet { defaults.set(smoothing, forKey: "smoothing"); push() } }
    var port: String { didSet { defaults.set(port, forKey: "port"); push() } }
    private var metricIDs: [String: String] { didSet { defaults.set(metricIDs, forKey: "metrics"); push() } }
    private var intervals: [String: Double] { didSet { defaults.set(intervals, forKey: "intervals") } }
    private var settings: [String: [String: String]] { didSet { defaults.set(settings, forKey: "settings") } }

    private let defaults = UserDefaults.standard
    private let nano = Nano()
    private var fetching = false
    private var settingsChanged = false

    private init() {
        activeID = defaults.string(forKey: "active") ?? "claude"
        smoothing = defaults.object(forKey: "smoothing") as? Int ?? 300
        port = defaults.string(forKey: "port") ?? ""
        metricIDs = defaults.dictionary(forKey: "metrics") as? [String: String] ?? [:]
        intervals = defaults.dictionary(forKey: "intervals") as? [String: Double] ?? [:]
        settings = defaults.dictionary(forKey: "settings") as? [String: [String: String]] ?? [:]
        if let data = defaults.data(forKey: "states"),
           let saved = try? JSONDecoder().decode([String: SourceState].self, from: data) {
            states = saved
        }
    }

    var source: any DataSource {
        SourceRegistry.all.first { $0.id == activeID } ?? SourceRegistry.all[0]
    }
    var state: SourceState { state(of: source) }
    func state(of source: any DataSource) -> SourceState { states[source.id] ?? SourceState() }

    func metricID(of source: any DataSource) -> String { metricIDs[source.id] ?? source.defaultMetricID }
    func setMetricID(_ id: String, of source: any DataSource) { metricIDs[source.id] = id }
    var metricID: String {
        get { metricID(of: source) }
        set { setMetricID(newValue, of: source) }
    }

    func interval(of source: any DataSource) -> Double { intervals[source.id] ?? 0 }
    func setInterval(_ value: Double, of source: any DataSource) { intervals[source.id] = value }

    func setting(_ key: String, of source: any DataSource) -> String? { settings[source.id]?[key] }
    func setSetting(_ key: String, _ value: String, of source: any DataSource) {
        settings[source.id, default: [:]][key] = value
        // Abgefragte Quellen warten auf ihren Takt, sonst droht „429“.
        if source.id == self.source.id, !source.isPolled { settingsChanged = true }
    }

    var metric: Metric? {
        state.metrics.first { $0.id == metricID } ?? state.metrics.first
    }

    /// Wie im SwiftBar-Skript: `Session%/Woche%`, `!` bei Fehlern.
    var menuTitle: String {
        let values = state.metrics.prefix(2).map { "\(Int($0.percent.rounded()))%" }
        let title = values.isEmpty ? "–" : values.joined(separator: "/")
        return state.error == nil ? title : title + " !"
    }

    func start() {
        // Ein beendetes Hilfsprogramm darf beim Schreiben nicht die App mitreißen.
        signal(SIGPIPE, SIG_IGN)
        nano.onState = { [weak self] state in
            Task { @MainActor in self?.nanoState = state }
        }
        push()
        nano.start()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [nano] _ in nano.reconnect() }
        Task {
            while true {
                await tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    func stop() { nano.shutdown() }

    /// Klick auf „Jetzt abfragen“: ohne Rücksicht auf Takt und Sperre.
    func refresh() { Task { await fetch() } }

    private func changed() {
        push()
        Task { await tick() }
    }

    private func push() {
        // Ohne Daten auf 0, damit nicht der Wert einer anderen Quelle stehen bleibt.
        nano.update(percent: metric?.percent ?? 0, smoothing: smoothing, port: port)
    }

    private var activityChecked = Date.distantPast
    private var lastActivity: Date?

    private func tick() async {
        let source = source
        let state = state
        let now = Date()
        if settingsChanged {
            settingsChanged = false
            return await fetch()
        }
        let fixed = interval(of: source)
        if fixed == 0, now.timeIntervalSince(activityChecked) >= 60 {
            activityChecked = now
            let directories = source.activityDirectories
            lastActivity = await Task.detached { Schedule.latestModification(in: directories) }.value
        }
        let wait = Schedule.interval(fixed: fixed, minimum: source.minimumInterval,
                                     lastActivity: lastActivity, now: now)
        let next = Schedule.next(lastFetch: state.lastFetch, interval: wait,
                                 resets: state.metrics.compactMap(\.resetsAt),
                                 blockedUntil: state.blockedUntil, now: now)
        nextFetch = next
        if next <= now { await fetch() }
    }

    private func fetch() async {
        guard !fetching else { return }
        fetching = true
        defer { fetching = false }
        let source = source
        var state = states[source.id] ?? SourceState()
        do {
            state.metrics = try await source.fetch(SourceSettings(values: settings[source.id] ?? [:]))
            state.error = nil
            state.blockedUntil = nil
            state.rateLimits = 0
        } catch SourceError.rateLimited(let retryAfter) {
            state.rateLimits += 1
            state.blockedUntil = Date().addingTimeInterval(
                Schedule.backoff(retryAfter: retryAfter, attempt: state.rateLimits))
            state.error = "Zu viele Anfragen (429)"
        } catch SourceError.failed(let message) {
            state.error = message
        } catch {
            state.error = error.localizedDescription
        }
        state.lastFetch = Date()
        states[source.id] = state
        if let data = try? JSONEncoder().encode(states) { defaults.set(data, forKey: "states") }
        push()
    }
}
