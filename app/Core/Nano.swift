import Foundation
import os

/// Verbindung zum Zeiger. Hält Wert und Glättung auf dem Nano aktuell und verbindet sich selbst neu.
final class Nano: @unchecked Sendable {
    enum State: Equatable, Sendable {
        case disconnected, needsPort, connected(String)
    }

    // Alle Variablen werden nur auf `queue` verwendet.
    private let queue = DispatchQueue(label: "nano")
    private let log = Logger(subsystem: "de.moinboards.UniversalNumberDisplay", category: "nano")
    private var descriptor: Int32 = -1
    private var timer: DispatchSourceTimer?
    private var percent: Double?
    private var smoothing = 300
    private var chosenPort = ""
    private var sentSmoothing: Int?
    private var sentPercent: Double?
    private var lastSend = Date.distantPast
    private var state = State.disconnected
    var onState: (@Sendable (State) -> Void)?

    func start() {
        queue.async {
            let timer = DispatchSource.makeTimerSource(queue: self.queue)
            timer.schedule(deadline: .now(), repeating: 1)
            timer.setEventHandler { self.sync() }
            timer.resume()
            self.timer = timer
        }
    }

    func update(percent: Double?, smoothing: Int, port: String) {
        queue.async {
            if port != self.chosenPort { self.disconnect() }
            self.chosenPort = port
            self.percent = percent
            self.smoothing = smoothing
            if self.descriptor >= 0 { self.sync() }
        }
    }

    func reconnect() { queue.async { self.disconnect() } }

    /// Beim Beenden: Zeiger auf 0.
    func shutdown() {
        queue.sync {
            timer?.cancel()
            if descriptor >= 0 { _ = send("0") }
            disconnect()
        }
    }

    static func availablePorts() -> [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: "/dev")) ?? []
        return names.filter { $0.hasPrefix("cu.usbserial") || $0.hasPrefix("cu.usbmodem") }
            .sorted().map { "/dev/" + $0 }
    }

    private func sync() {
        if descriptor < 0 { connect() }
        guard descriptor >= 0 else { return }
        if sentSmoothing != smoothing {
            guard send("g\(smoothing)") else { return disconnect() }
            sentSmoothing = smoothing
        }
        // Alle 5 s wiederholen, damit ein abgezogener Nano auffällt.
        if let percent, percent != sentPercent || Date().timeIntervalSince(lastSend) >= 5 {
            guard send(String(format: "%.1f", percent)) else { return disconnect() }
            sentPercent = percent
            lastSend = Date()
        }
    }

    private func connect() {
        let ports = Self.availablePorts()
        // Ein fremdes Gerät nicht ungefragt öffnen: das kann es neu starten.
        let port: String
        if ports.contains(chosenPort) {
            port = chosenPort
        } else if ports.count == 1 {
            port = ports[0]
        } else {
            return set(ports.isEmpty ? .disconnected : .needsPort)
        }
        let fd = open(port, O_RDWR | O_NOCTTY | O_NONBLOCK)
        guard fd >= 0 else { return set(.disconnected) }
        var options = termios()
        guard ioctl(fd, TIOCEXCL) == 0, tcgetattr(fd, &options) == 0 else {
            close(fd)
            return set(.disconnected)
        }
        cfmakeraw(&options)
        cfsetspeed(&options, speed_t(B115200))
        options.c_cflag |= tcflag_t(CLOCAL | CREAD)
        tcsetattr(fd, TCSANOW, &options)
        descriptor = fd
        // Das Öffnen startet den Nano neu.
        guard readLine(timeout: 4) == "READY" else { return disconnect() }
        log.info("verbunden mit \(port, privacy: .public)")
        set(.connected(port))
    }

    private func disconnect() {
        if descriptor >= 0 { close(descriptor) }
        descriptor = -1
        sentSmoothing = nil
        sentPercent = nil
        set(.disconnected)
    }

    private func set(_ new: State) {
        guard new != state else { return }
        state = new
        onState?(new)
    }

    private func send(_ line: String) -> Bool {
        let bytes = Array((line + "\n").utf8)
        guard write(descriptor, bytes, bytes.count) == bytes.count,
              let reply = readLine(timeout: 1), reply.hasPrefix("OK") else {
            log.error("keine Bestätigung für \(line, privacy: .public)")
            return false
        }
        log.debug("\(line, privacy: .public) -> \(reply, privacy: .public)")
        return true
    }

    private func readLine(timeout: TimeInterval) -> String? {
        var line = [UInt8]()
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            var poller = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&poller, 1, 50) > 0 else { continue }
            var byte: UInt8 = 0
            guard read(descriptor, &byte, 1) == 1 else { return nil }
            if byte == 10 { return String(decoding: line, as: UTF8.self) }
            if byte != 13 { line.append(byte) }
        }
        return nil
    }
}
