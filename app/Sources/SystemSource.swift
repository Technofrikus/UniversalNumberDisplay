import Foundation

/// Download, Upload, Prozessor, Arbeitsspeicher und Speicherdruck dieses Macs.
struct SystemSource: DataSource {
    let id = "system"
    let name = "System"
    let symbol = "desktopcomputer"
    let defaultMetricID = "download"
    let metricChoices = [(id: "download", label: "Download"), (id: "upload", label: "Upload"),
                         (id: "cpu", label: "Prozessor"), (id: "ram", label: "Arbeitsspeicher"),
                         (id: "pressure", label: "Speicherdruck")]
    let settingsSections = [SettingSection(
        title: "Skala",
        footer: "Logarithmisch reicht die Skala über drei Zehnerstufen, bei 1000 Mbit/s also 1 – 10 – 100 – 1000.",
        fields: [SettingField(key: "maxDownMbit", label: "100 % entspricht",
                              kind: .number(default: 800, unit: "Mbit/s"), metrics: ["download"]),
                 SettingField(key: "maxUpMbit", label: "100 % entspricht",
                              kind: .number(default: 400, unit: "Mbit/s"), metrics: ["upload"]),
                 SettingField(key: "log", label: "Logarithmisch",
                              kind: .toggle(default: false), metrics: ["download", "upload"])])]

    private let sampler = SystemSampler()

    /// In der Menüleiste ist wenig Platz: „M“ statt „Mbit/s“.
    func menuTitle(_ metrics: [Metric], selected: Metric) -> String {
        selected.valueText.replacing("Mbit/s", with: "M")
    }

    /// Mindestens dreistellig, falls der Höchstwert niedrig eingestellt ist.
    func widestMenuTitle(selected: Metric) -> String? {
        let widest = Metric(id: selected.id, label: selected.label,
                            value: max(selected.range.upperBound.rounded(), 100), unit: selected.unit)
        return menuTitle([], selected: widest)
    }

    func fetch(_ settings: SourceSettings) async throws -> [Metric] {
        let load = try await sampler.load()
        let logarithmic = settings.flag("log", default: false)
        func rate(_ id: String, _ label: String, _ bytes: Double, _ key: String, _ fallback: Double) -> Metric {
            Metric(id: id, label: label, value: bytes * 8 / 1_000_000,
                   range: 0...max(settings.number(key, default: fallback), 0.001),
                   unit: "Mbit/s", logarithmic: logarithmic)
        }
        return [rate("download", "Download", load.down, "maxDownMbit", 800),
                rate("upload", "Upload", load.up, "maxUpMbit", 400),
                Metric(id: "cpu", label: "Prozessor", value: load.cpu),
                Metric(id: "ram", label: "Arbeitsspeicher", value: load.memory),
                Metric(id: "pressure", label: "Speicherdruck", value: load.pressure)]
    }
}

/// Raten brauchen zwei Messungen, deshalb merkt sich der Sampler die letzte.
private actor SystemSampler {
    struct Load { var down, up, cpu, memory, pressure: Double }
    private struct Sample {
        var time: Date
        var bytes: [String: (received: UInt32, sent: UInt32)]
        var busy, total: UInt32
    }
    private var last: Sample?

    func load() async throws -> Load {
        // Nach einer Pause wäre der Mittelwert veraltet: neu ansetzen.
        if last.map({ Date().timeIntervalSince($0.time) > 30 }) ?? true {
            last = try sample()
            try await Task.sleep(for: .milliseconds(500))
        }
        let now = try sample()
        let before = last ?? now
        last = now
        let seconds = max(now.time.timeIntervalSince(before.time), 0.1)
        var down = 0.0, up = 0.0
        for (name, bytes) in now.bytes {
            guard let old = before.bytes[name] else { continue }
            // Die Zähler sind 32 Bit breit und laufen über.
            down += Double(bytes.received &- old.received)
            up += Double(bytes.sent &- old.sent)
        }
        let ticks = now.total &- before.total
        let cpu = ticks > 0 ? Double(now.busy &- before.busy) / Double(ticks) * 100 : 0
        return Load(down: down / seconds, up: up / seconds, cpu: cpu, memory: try memory(), pressure: try pressure())
    }

    private func sample() throws -> Sample {
        var info = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw SourceError.failed("Prozessorwerte nicht lesbar") }
        let (user, system, idle, nice) = info.cpu_ticks
        let busy = user &+ system &+ nice

        var bytes: [String: (received: UInt32, sent: UInt32)] = [:]
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { throw SourceError.failed("Netzwerkwerte nicht lesbar") }
        defer { freeifaddrs(list) }
        var entry = list
        while let current = entry {
            let interface = current.pointee
            entry = interface.ifa_next
            let name = String(cString: interface.ifa_name)
            // Nur echte Anschlüsse, sonst zählt VPN-Verkehr doppelt.
            guard name.hasPrefix("en"), interface.ifa_addr?.pointee.sa_family == UInt8(AF_LINK),
                  let data = interface.ifa_data?.assumingMemoryBound(to: if_data.self) else { continue }
            bytes[name] = (data.pointee.ifi_ibytes, data.pointee.ifi_obytes)
        }
        return Sample(time: Date(), bytes: bytes, busy: busy, total: busy &+ idle)
    }

    /// Anteil des Speichers, den der Kernel nicht mehr als frei verfügbar zählt
    /// (100 minus „System-wide memory free percentage“ von `memory_pressure`).
    private func pressure() throws -> Double {
        var free: Int32 = 0
        var size = MemoryLayout<Int32>.size
        guard sysctlbyname("kern.memorystatus_level", &free, &size, nil, 0) == 0 else {
            throw SourceError.failed("Speicherdruck nicht lesbar")
        }
        return Double(100 - free)
    }

    /// Belegt wie in der Aktivitätsanzeige: aktiv, fest verdrahtet und komprimiert.
    private func memory() throws -> Double {
        var info = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { throw SourceError.failed("Speicherwerte nicht lesbar") }
        var page: vm_size_t = 0
        host_page_size(mach_host_self(), &page)
        let used = Double(info.internal_page_count) - Double(info.purgeable_count)
            + Double(info.wire_count) + Double(info.compressor_page_count)
        return used * Double(page) / Double(ProcessInfo.processInfo.physicalMemory) * 100
    }
}
