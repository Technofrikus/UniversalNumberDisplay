import XCTest

final class CoreTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_000_000)

    func testParse() {
        let json = #"{"five_hour":{"utilization":47.0,"resets_at":"2026-12-26T22:00:00.123456+00:00"},"seven_day":{"utilization":63,"resets_at":null},"seven_day_opus":null}"#
        let metrics = ClaudeSource.parse(Data(json.utf8))
        XCTAssertEqual(metrics.map(\.id), ["session", "week"])
        XCTAssertEqual(metrics.map(\.value), [47, 63])
        XCTAssertNotNil(metrics[0].resetsAt)
        XCTAssertNil(metrics[1].resetsAt)
        XCTAssertTrue(ClaudeSource.parse(Data("nope".utf8)).isEmpty)
    }

    func testParseOpenAI() throws {
        let reply = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":12,"windowDurationMins":300,"resetsAt":1000600},"secondary":{"usedPercent":34,"windowDurationMins":10080,"resetsAt":null}}}}"#
        let metrics = try OpenAISource.parse(Data(reply.utf8))
        XCTAssertEqual(metrics.map(\.id), ["session", "week"])
        XCTAssertEqual(metrics.map(\.value), [12, 34])
        let free = #"{"id":2,"result":{"rateLimits":{"primary":{"usedPercent":0,"windowDurationMins":43200},"secondary":null}}}"#
        XCTAssertEqual(try OpenAISource.parse(Data(free.utf8)).map(\.id), ["month"])
        let expired = #"{"id":2,"error":{"message":"GET x failed: 401 Unauthorized"}}"#
        XCTAssertThrowsError(try OpenAISource.parse(Data(expired.utf8)))
    }

    func testPercent() {
        XCTAssertEqual(Metric(id: "a", label: "", value: 25, range: 0...50).percent, 50)
        XCTAssertEqual(Metric(id: "a", label: "", value: 130).percent, 100)
        XCTAssertEqual(Metric(id: "a", label: "", value: .nan).percent, 0)
    }

    func testSystemMenuTitle() {
        func metric(_ value: Double, max: Double) -> Metric {
            Metric(id: "download", label: "", value: value, range: 0...max, unit: "Mbit/s")
        }
        let source = SystemSource()
        XCTAssertEqual(source.menuTitle([], selected: metric(96, max: 800)), "96 M")
        XCTAssertEqual(source.widestMenuTitle(selected: metric(3, max: 800)), "800 M")
        XCTAssertEqual(source.widestMenuTitle(selected: metric(3, max: 40)), "100 M")
        XCTAssertEqual(source.widestMenuTitle(selected: Metric(id: "cpu", label: "", value: 7)), "100 %")
    }

    func testInterval() {
        XCTAssertEqual(Schedule.interval(fixed: 0, minimum: 300, lastActivity: now - 60, now: now), 300)
        XCTAssertEqual(Schedule.interval(fixed: 0, minimum: 300, lastActivity: now - 3600, now: now), 1200)
        XCTAssertEqual(Schedule.interval(fixed: 60, minimum: 300, lastActivity: nil, now: now), 300)
    }

    func testNext() {
        XCTAssertEqual(Schedule.next(lastFetch: nil, interval: 300, resets: [], blockedUntil: nil, now: now), now)
        XCTAssertEqual(Schedule.next(lastFetch: now, interval: 300, resets: [now + 100], blockedUntil: nil, now: now), now + 110)
        XCTAssertEqual(Schedule.next(lastFetch: now, interval: 300, resets: [now - 100], blockedUntil: nil, now: now), now + 300)
        XCTAssertEqual(Schedule.next(lastFetch: now, interval: 300, resets: [now + 100], blockedUntil: now + 900, now: now), now + 900)
    }

    func testLogarithmic() {
        func percent(_ value: Double) -> Double {
            Metric(id: "a", label: "", value: value, range: 0...100, logarithmic: true).percent
        }
        XCTAssertEqual(percent(100), 100, accuracy: 0.001)
        XCTAssertEqual(percent(10), 66.667, accuracy: 0.001)
        XCTAssertEqual(percent(0.1), 0, accuracy: 0.001)
        XCTAssertEqual(percent(0), 0)
    }

    func testRemaining() {
        XCTAssertEqual(Schedule.remaining(until: now + 2 * 86400 + 5 * 3600, from: now), "2d 5h")
        XCTAssertEqual(Schedule.remaining(until: now + 3 * 3600 + 720, from: now), "3h 12m")
        XCTAssertEqual(Schedule.remaining(until: now - 60, from: now), "0m")
    }

    func testPortCandidates() {
        let ports = ["/dev/cu.usbmodem1", "/dev/cu.usbserial-2"]
        XCTAssertEqual(Nano.candidates(available: ports, chosen: "", last: nil), ports)
        XCTAssertEqual(Nano.candidates(available: ports, chosen: "", last: ports[1]), [ports[1], ports[0]])
        XCTAssertEqual(Nano.candidates(available: ports, chosen: ports[1], last: ports[0]), [ports[1]])
        XCTAssertEqual(Nano.candidates(available: ports, chosen: "/dev/cu.weg", last: "/dev/cu.alt"), ports)
    }

    func testBackoff() {
        XCTAssertEqual(Schedule.backoff(retryAfter: 42, attempt: 3), 42)
        XCTAssertEqual(Schedule.backoff(retryAfter: nil, attempt: 1), 300)
        XCTAssertEqual(Schedule.backoff(retryAfter: 0, attempt: 2), 600)
        XCTAssertEqual(Schedule.backoff(retryAfter: nil, attempt: 20), 3600)
    }
}
