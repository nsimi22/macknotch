import XCTest
@testable import PerchCore

final class NowPlayingTests: XCTestCase {
    private let captured = Date(timeIntervalSince1970: 1_000)

    private func parse(_ player: MediaPlayer, _ fields: [String]) -> NowPlaying? {
        NowPlaying(
            player: player,
            scriptOutput: fields.joined(separator: "\u{1F}") + "\n",
            capturedAt: captured
        )
    }

    func testReadsSpotifyWithMillisecondDuration() throws {
        let track = try XCTUnwrap(parse(.spotify, [
            "playing", "Song, Part 2", "Artist", "Album", "185000", "12.5", "https://i.scdn.co/image/abc",
        ]))
        XCTAssertTrue(track.isPlaying)
        XCTAssertEqual(track.title, "Song, Part 2")
        XCTAssertEqual(track.duration, 185)
        XCTAssertEqual(track.position, 12.5)
        XCTAssertEqual(track.artworkURL?.host, "i.scdn.co")
    }

    func testReadsCommaDecimalsFromAppleMusic() throws {
        let track = try XCTUnwrap(parse(.appleMusic, ["paused", "Song", "", "", "185,25", "12,5", ""]))
        XCTAssertFalse(track.isPlaying)
        XCTAssertEqual(track.duration, 185.25)
        XCTAssertEqual(track.position, 12.5)
        XCTAssertNil(track.artworkURL)
    }

    func testStoppedOrBrokenOutputIsNil() {
        XCTAssertNil(NowPlaying(player: .spotify, scriptOutput: "stopped\n", capturedAt: captured))
        XCTAssertNil(NowPlaying(player: .spotify, scriptOutput: "", capturedAt: captured))
        XCTAssertNil(parse(.spotify, ["playing", "", "", "", "0", "0", ""]))
    }

    func testPositionAdvancesOnlyWhilePlayingAndStopsAtTheEnd() throws {
        var track = try XCTUnwrap(parse(.appleMusic, ["playing", "Song", "", "", "100", "40", ""]))
        XCTAssertEqual(track.position(at: captured.addingTimeInterval(10)), 50)
        XCTAssertEqual(track.progress(at: captured.addingTimeInterval(500)), 1)
        track.isPlaying = false
        XCTAssertEqual(track.position(at: captured.addingTimeInterval(10)), 40)
        track.duration = 0
        XCTAssertEqual(track.progress(at: captured), 0)
    }

    func testPlayingAppWinsOverPausedOne() throws {
        let paused = try XCTUnwrap(parse(.spotify, ["paused", "A", "", "", "1", "0", ""]))
        let playing = try XCTUnwrap(parse(.appleMusic, ["playing", "B", "", "", "1", "0", ""]))
        XCTAssertEqual(NowPlaying.preferred(among: [paused, playing]), playing)
        XCTAssertEqual(NowPlaying.preferred(among: [paused]), paused)
        XCTAssertNil(NowPlaying.preferred(among: []))
    }

    func testSubtitleSkipsMissingParts() throws {
        var track = try XCTUnwrap(parse(.spotify, ["playing", "Song", "Artist", "Album", "1", "0", ""]))
        XCTAssertEqual(track.subtitle, "Artist · Album")
        track.album = ""
        XCTAssertEqual(track.subtitle, "Artist")
    }

    func testSameTrackIgnoresPositionButNotAlbum() throws {
        let track = try XCTUnwrap(parse(.appleMusic, ["playing", "Song", "Artist", "Album", "9", "0", ""]))
        var other = track
        other.position = 5
        other.isPlaying = false
        XCTAssertTrue(track.isSameTrack(as: other))
        other.album = "Live"
        XCTAssertFalse(track.isSameTrack(as: other))
    }

    func testScriptsCheckThePlayerIsOpenFirst() {
        for player in MediaPlayer.allCases {
            let commands: [MediaPlayer.Command] = [.playPause, .next, .previous]
            var sources = [player.statusScript] + commands.map(player.script(for:))
            if player == .appleMusic { sources.append(MediaPlayer.appleMusicArtworkScript(savingTo: "/tmp/cover")) }
            for source in sources {
                XCTAssertTrue(source.hasPrefix("if application id \"\(player.bundleID)\" is not running then return"), source)
            }
        }
    }

    func testArtworkScriptEscapesThePath() {
        let script = MediaPlayer.appleMusicArtworkScript(savingTo: "/tmp/a\"b\\c")
        XCTAssertTrue(script.contains(#"POSIX file "/tmp/a\"b\\c""#), script)
    }

    func testPlaybackTime() {
        XCTAssertEqual(playbackTime(187.9), "3:07")
        XCTAssertEqual(playbackTime(3723), "1:02:03")
        XCTAssertEqual(playbackTime(-4), "0:00")
    }
}

final class AgendaTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 2026-01-05 22:00 UTC
    private let now = Date(timeIntervalSince1970: 1_767_650_400)

    private func event(_ id: String, startsIn minutes: Double, lasts: Double = 30, allDay: Bool = false) -> AgendaEvent {
        let start = now.addingTimeInterval(minutes * 60)
        return AgendaEvent(id: id, title: id, start: start, end: start.addingTimeInterval(lasts * 60), isAllDay: allDay)
    }

    func testUpcomingDropsEndedAndPutsAllDayLast() {
        let events = [
            event("all-day", startsIn: -600, lasts: 1440, allDay: true),
            event("later", startsIn: 60),
            event("ended", startsIn: -30),
            event("running", startsIn: -10),
        ]
        XCTAssertEqual(Agenda.upcoming(events, now: now, limit: 5).map(\.id), ["running", "later", "all-day"])
        XCTAssertEqual(Agenda.upcoming(events, now: now, limit: 1).map(\.id), ["running"])
    }

    func testRelativeLabels() {
        func label(_ event: AgendaEvent) -> String {
            Agenda.relativeLabel(for: event, now: now, calendar: calendar)
        }
        XCTAssertEqual(label(event("a", startsIn: -5)), "Now")
        XCTAssertEqual(label(event("a", startsIn: 11.5)), "In 12 min")
        XCTAssertEqual(label(event("a", startsIn: 60)), "In 1 h")
        XCTAssertEqual(label(event("a", startsIn: 95)), "In 1 h 35 min")
        XCTAssertEqual(label(event("a", startsIn: 180)), "Tomorrow")
        XCTAssertEqual(label(event("a", startsIn: 3 * 1440)), "In 3 days")
        XCTAssertEqual(label(event("a", startsIn: -600, lasts: 1440, allDay: true)), "All day")
        XCTAssertEqual(label(event("a", startsIn: 120, lasts: 1440, allDay: true)), "Tomorrow")
    }
}

final class ShelfListTests: XCTestCase {
    private let a = URL(fileURLWithPath: "/tmp/a.txt")
    private let b = URL(fileURLWithPath: "/tmp/b.txt")

    func testAddKeepsOrderAndSkipsDuplicatesAndWebLinks() {
        var shelf = ShelfList()
        shelf.add([b, a, URL(fileURLWithPath: "/tmp/x/../b.txt"), URL(string: "https://example.com")!])
        XCTAssertEqual(shelf.paths, ["/tmp/b.txt", "/tmp/a.txt"])
    }

    func testRemoveAndMissingFiles() {
        var shelf = ShelfList(files: [a, b])
        shelf.remove(a)
        XCTAssertEqual(shelf.files, [b])
        shelf.removeMissing { _ in false }
        XCTAssertTrue(shelf.files.isEmpty)
    }

    func testKeepsFilesOnDisconnectedDrive() {
        let file = URL(fileURLWithPath: "/Volumes/USB/a.txt")
        var shelf = ShelfList(files: [file])
        shelf.removeMissing { _ in false }
        XCTAssertEqual(shelf.files, [file])
        shelf.removeMissing { $0.path == "/Volumes/USB" }
        XCTAssertTrue(shelf.files.isEmpty)
    }

    func testPathsRoundTrip() {
        let shelf = ShelfList(files: [a, b])
        XCTAssertEqual(ShelfList(paths: shelf.paths), shelf)
    }
}

#if os(macOS)
/// Compiles the scripts without running them. Only Music ships with macOS, so Spotify's
/// scripts cannot be checked this way.
final class AppleMusicScriptTests: XCTestCase {
    func testScriptsCompile() throws {
        let player = MediaPlayer.appleMusic
        let commands: [MediaPlayer.Command] = [.playPause, .next, .previous]
        for source in [player.statusScript, MediaPlayer.appleMusicArtworkScript(savingTo: "/tmp/cover")] + commands.map(player.script(for:)) {
            let script = try XCTUnwrap(NSAppleScript(source: source))
            var error: NSDictionary?
            XCTAssertTrue(script.compileAndReturnError(&error), "\(error ?? [:]) in \(source)")
        }
    }
}
#endif
