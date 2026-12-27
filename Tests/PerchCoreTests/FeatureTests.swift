import XCTest
@testable import PerchCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

private let start = Date(timeIntervalSince1970: 1_767_650_400)

final class LayoutTests: XCTestCase {
    func testTileRowHitTesting() {
        let row = TileRow(count: 3, bounds: CGRect(x: 10, y: 0, width: 320, height: 50), spacing: 10)
        XCTAssertEqual(row.tileWidth, 100)
        XCTAssertEqual(row.index(at: CGPoint(x: 10, y: 10)), 0)
        XCTAssertNil(row.index(at: CGPoint(x: 115, y: 10)), "between tiles")
        XCTAssertEqual(row.index(at: CGPoint(x: 325, y: 10)), 2)
        XCTAssertNil(row.index(at: CGPoint(x: 50, y: 60)))
        XCTAssertNil(TileRow(count: 0, bounds: row.bounds).index(at: CGPoint(x: 50, y: 10)))
    }

    func testSnapFramesUseTopLeftOrigin() {
        // A 1440x900 main screen with a 25 pt menu bar and a 75 pt Dock.
        let visible = CGRect(x: 0, y: 75, width: 1440, height: 800)
        func frame(_ layout: SnapLayout) -> CGRect {
            layout.accessibilityFrame(visibleFrame: visible, primaryScreenHeight: 900)
        }
        XCTAssertEqual(frame(.maximize), CGRect(x: 0, y: 25, width: 1440, height: 800))
        XCTAssertEqual(frame(.bottomRight), CGRect(x: 720, y: 425, width: 720, height: 400))
        XCTAssertEqual(frame(.centerThird), CGRect(x: 480, y: 25, width: 480, height: 800))
    }

    func testSnapOnScreenAboveMain() {
        let visible = CGRect(x: -200, y: 900, width: 1000, height: 975)
        let frame = SnapLayout.leftHalf.accessibilityFrame(visibleFrame: visible, primaryScreenHeight: 900)
        XCTAssertEqual(frame, CGRect(x: -200, y: -975, width: 500, height: 975))
    }

    func testAvailableURLNeverOverwrites() {
        let folder = URL(fileURLWithPath: "/tmp/x")
        let taken: Set<String> = ["Archive.zip", "Archive 2.zip"]
        let url = availableURL(in: folder, name: "Archive", extension: "zip") { taken.contains($0.lastPathComponent) }
        XCTAssertEqual(url.lastPathComponent, "Archive 3.zip")
    }

    func testOnlyImagesThatAreNotPNGConvert() {
        let files = ["a.HEIC", "b.png", "c.pdf", "d.jpg"].map { URL(fileURLWithPath: "/tmp/\($0)") }
        XCTAssertEqual(DropAction.convertible(files).map(\.lastPathComponent), ["a.HEIC", "d.jpg"])
    }
}

final class FocusTimerTests: XCTestCase {
    func testPauseKeepsRemainingTime() {
        var timer = FocusTimer()
        XCTAssertEqual(timer.remaining(at: start), 1500)
        timer.toggle(at: start)
        timer.toggle(at: start.addingTimeInterval(600))
        XCTAssertFalse(timer.isRunning)
        XCTAssertEqual(timer.remaining(at: start.addingTimeInterval(9999)), 900)
        timer.toggle(at: start.addingTimeInterval(1000))
        XCTAssertEqual(timer.remaining(at: start.addingTimeInterval(1100)), 800)
    }

    func testFinishesOnceEvenAfterSleep() {
        var timer = FocusTimer()
        timer.toggle(at: start)
        XCTAssertNil(timer.finishIfDue(at: start.addingTimeInterval(1499)))
        XCTAssertEqual(timer.finishIfDue(at: start.addingTimeInterval(9000)), .work)
        XCTAssertNil(timer.finishIfDue(at: start.addingTimeInterval(9001)))
        XCTAssertEqual(timer.session, .shortBreak)
        XCTAssertFalse(timer.isRunning)
    }

    func testLongBreakAfterFourSessionsThenStartsOver() {
        var timer = FocusTimer()
        for _ in 0..<3 { timer.skip(); timer.skip() }
        timer.skip()
        XCTAssertEqual(timer.session, .longBreak)
        timer.skip()
        XCTAssertEqual(timer.session, .work)
        XCTAssertEqual(timer.completed, 0)
    }
}

final class LiveActivityTests: XCTestCase {
    func testPriority() throws {
        let media = try XCTUnwrap(NowPlaying(
            player: .spotify, scriptOutput: ["playing", "S", "", "", "1", "0", ""].joined(separator: "\u{1F}"),
            capturedAt: start
        ))
        let soon = AgendaEvent(id: "a", title: "a", start: start + 300, end: start + 900)
        let later = AgendaEvent(id: "b", title: "b", start: start + 3000, end: start + 9000)
        var timer = FocusTimer()
        func current(_ events: [AgendaEvent], notice: LiveActivity? = nil) -> LiveActivity? {
            LiveActivity.current(notice: notice, timer: timer, events: events, media: media, now: start)
        }
        XCTAssertEqual(current([later]), .media(media))
        XCTAssertEqual(current([later, soon]), .event(soon))
        timer.toggle(at: start)
        XCTAssertEqual(current([soon]), .timer(timer))
        let notice = LiveActivity.notice(symbol: "speaker", text: "50%")
        XCTAssertEqual(current([soon], notice: notice), notice)
    }
}

final class WeatherTests: XCTestCase {
    func testReadsForecastAndSkipsPastAndMissingHours() throws {
        let json = """
        {"utc_offset_seconds":3600,
         "current":{"temperature_2m":4.6,"apparent_temperature":1.2,"relative_humidity_2m":80,"wind_speed_10m":12.5,"weather_code":61,"is_day":0},
         "hourly":{"time":[1767643200,1767650400,1767654000,1767657600],"temperature_2m":[1,2,null,4],"weather_code":[0,1,2,3],"is_day":[1,1,1,0]},
         "daily":{"time":[1767567600],"temperature_2m_max":[7],"temperature_2m_min":[-2],"weather_code":[71]}}
        """
        let report = try OpenMeteo.report(from: Data(json.utf8), now: start)
        XCTAssertEqual(report.temperature, 4.6)
        XCTAssertFalse(report.isDay)
        XCTAssertEqual(report.hours.map(\.temperature), [2, 4])
        XCTAssertEqual(report.hours.map(\.isDay), [true, false])
        XCTAssertEqual(report.days.first?.low, -2)
        XCTAssertEqual(report.timeZone.secondsFromGMT(), 3600)
        XCTAssertEqual(OpenMeteo.condition(for: report.code).text, "Rain")
    }

    func testPlaceSearch() throws {
        let found = Data(#"{"results":[{"name":"Köln","latitude":50.9,"longitude":6.9,"country":"DE"}]}"#.utf8)
        XCTAssertEqual(try OpenMeteo.place(from: found)?.name, "Köln")
        XCTAssertNil(try OpenMeteo.place(from: Data("{}".utf8)))
        XCTAssertEqual(OpenMeteo.searchURL(for: "New York&x=1")?.query, "name=New%20York%26x%3D1&count=1")
    }
}

final class LogTests: XCTestCase {
    func testLogsStartOverOnANewDay() {
        var health = HealthLog(day: "2026-01-05")
        health.addWater(2)
        health.addWater(-5)
        XCTAssertEqual(health.water, 0)
        health.addBreak()
        health.startDay("2026-01-05")
        XCTAssertEqual(health.breaks, 1)
        health.startDay("2026-01-06")
        XCTAssertEqual(health, HealthLog(day: "2026-01-06"))
    }

    func testUsageRanksAppsAndIgnoresNegativeTime() {
        var usage = UsageLog(day: "x")
        usage.add(60, to: "Mail")
        usage.add(120, to: "Safari")
        usage.add(30, to: "Mail")
        usage.add(-500, to: "Safari")
        XCTAssertEqual(usage.top(1).first?.app, "Safari")
        XCTAssertEqual(usage.top(5).map(\.seconds), [120, 90])
        XCTAssertEqual(usage.total, 210)
        XCTAssertEqual(durationText(59), "Under a minute")
        XCTAssertEqual(durationText(7500), "2 h 5 min")
    }

    func testClipboardMovesRepeatsToFrontAndStaysSmall() {
        var history = ClipboardHistory(limit: 2)
        ["a", "b", "a", "  \n", "c"].forEach { history.add($0) }
        XCTAssertEqual(history.items, ["c", "a"])
    }

    func testNoteTitle() {
        XCTAssertEqual(Note(text: "\n  \n  Shopping \nmilk").title, "Shopping")
        XCTAssertEqual(Note().title, "New note")
    }
}

final class ServiceTests: XCTestCase {
    func testLyricsPickTheCurrentLine() throws {
        let lyrics = try XCTUnwrap(Lyrics(lrc: "[ar:Someone]\n[00:10.50] First\n[00:20.00][01:00.00] Chorus\n"))
        XCTAssertNil(lyrics.line(at: 5))
        XCTAssertEqual(lyrics.line(at: 12), "First")
        XCTAssertEqual(lyrics.lines.map(\.time), [10.5, 20, 60])
        XCTAssertNil(Lyrics(lrc: "just words"))
        XCTAssertNil(Lyrics.decode(Data(#"{"syncedLyrics":null}"#.utf8)))
    }

    func testBluetoothBatteries() {
        let json = """
        {"SPBluetoothDataType":[{"device_connected":[
          {"My AirPods":{"device_batteryLevelLeft":"90%","device_batteryLevelRight":"85 %","device_minorType":"Headphones"}},
          {"Magic Keyboard":{"device_minorType":"Keyboard"}}],
          "device_not_connected":[{"Old Mouse":{"device_batteryLevelMain":"5%"}}]}]}
        """
        let devices = BluetoothDevice.parse(Data(json.utf8))
        XCTAssertEqual(devices.map(\.name), ["Magic Keyboard", "My AirPods"])
        XCTAssertEqual(devices[1].batteries.map(\.percent), [90, 85])
        XCTAssertEqual(devices[1].symbolName, "airpods")
        XCTAssertEqual(BluetoothDevice.parse(Data("oops".utf8)), [])
    }

    func testPullRequests() throws {
        let json = """
        {"items":[{"id":7,"title":"Fix it","html_url":"https://github.com/o/r/pull/1",
          "repository_url":"https://api.github.com/repos/o/r","user":{"login":"sam"}}]}
        """
        let request = try XCTUnwrap(PullRequest.fromGitHub(Data(json.utf8)).first)
        XCTAssertEqual(request.repository, "o/r")
        XCTAssertEqual(request.author, "sam")
    }

    func testAgentSessionReadsLastMessageFromCutOffLog() throws {
        let log = """
        tent":"cut off"}}
        {"type":"user","cwd":"/Users/me/app","message":{"role":"user","content":"Fix the bug"}}
        {"type":"assistant","cwd":"/Users/me/app","message":{"content":[{"type":"text","text":"On it"},{"type":"tool_use","name":"Bash"}]}}
        {"type":"system","cwd":"/Users/me/app"}
        """
        let session = try XCTUnwrap(AgentSession(id: "1", log: log, updatedAt: start))
        XCTAssertEqual(session.project, "app")
        XCTAssertEqual(session.lastMessage, "Using Bash")
        XCTAssertEqual(session.startFolder, "/Users/me/app")
        let moved = AgentSession(id: "1", start: #"{"type":"mode"}"# + "\n" + #"{"cwd":"/Users/me"}"#, log: log, updatedAt: start)
        XCTAssertEqual(moved?.startFolder, "/Users/me")
        XCTAssertNil(AgentSession(id: "1", log: "{}", updatedAt: start))
    }

    func testOllamaMessages() throws {
        let body = try ChatRequest.body(model: "m", messages: [ChatMessage(role: .user, text: "hi")])
        let sent = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        XCTAssertEqual(sent["stream"] as? Bool, false)
        XCTAssertEqual((sent["messages"] as? [[String: String]])?.first?["content"], "hi")
        XCTAssertEqual(try Ollama.reply(from: Data(#"{"message":{"role":"assistant","content":" yes\n"}}"#.utf8)), "yes")
    }
}
