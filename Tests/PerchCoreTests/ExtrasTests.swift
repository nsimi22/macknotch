import XCTest
@testable import PerchCore

private func data(_ text: String) -> Data { Data(text.utf8) }

final class ApprovalTests: XCTestCase {
    private let script = "/Users/me/Library/Application Support/Perch/it's.sh"

    func testShowsTheWholeCommand() throws {
        let input = #"{"session_id":"s","cwd":"/Users/me/app","transcript_path":"/l","tool_name":"Bash","tool_input":{"command":"rm -rf build && make","description":"Clean"}}"#
        let request = try XCTUnwrap(ApprovalRequest(id: "1", hookInput: data(input)))
        XCTAssertEqual(request.detail, "rm -rf build && make")
        XCTAssertEqual(request.project, "app")
        let write = #"{"tool_name":"Write","tool_input":{"file_path":"/a/b","content":"x"}}"#
        XCTAssertTrue(try XCTUnwrap(ApprovalRequest(id: "2", hookInput: data(write))).detail.contains("/a/b"))
        XCTAssertNil(ApprovalRequest(id: "3", hookInput: data("{}")))
    }

    func testAnswersAreValid() throws {
        for allow in [true, false] {
            let root = try XCTUnwrap(
                JSONSerialization.jsonObject(with: ApprovalRequest.answer(allow: allow)) as? [String: Any]
            )
            let output = try XCTUnwrap(root["hookSpecificOutput"] as? [String: Any])
            XCTAssertEqual(output["hookEventName"] as? String, "PermissionRequest")
            XCTAssertEqual((output["decision"] as? [String: Any])?["behavior"] as? String, allow ? "allow" : "deny")
        }
    }

    func testShowsEverySetting() throws {
        let bash = #"{"tool_name":"Bash","tool_input":{"command":"ls","description":"List","dangerouslyDisableSandbox":true}}"#
        let detail = try XCTUnwrap(ApprovalRequest(id: "1", hookInput: data(bash))).detail
        XCTAssertTrue(detail.hasPrefix("ls\n"))
        XCTAssertTrue(detail.contains("dangerouslyDisableSandbox"))
        let other = #"{"tool_name":"mcp__a__run","tool_input":{"command":"restart","description":"d","host":"prod"}}"#
        let otherDetail = try XCTUnwrap(ApprovalRequest(id: "2", hookInput: data(other))).detail
        XCTAssertTrue(otherDetail.contains("prod") && otherDetail.contains("description"))
    }

    func testSeesAnswerInTerminal() throws {
        let asked = Date(timeIntervalSince1970: 1_798_384_595.8)
        let input = #"{"tool_name":"Bash","tool_input":{"command":"make","description":"Build"}}"#
        let request = try XCTUnwrap(ApprovalRequest(id: "1", hookInput: data(input)))
        func log(_ time: String, answered id: String) -> String {
            #"cut off"}"# + "\n"
                + #"{"message":{"content":[{"type":"tool_use","id":"a","name":"Bash","input":{"command":"ls"}}]}}"# + "\n"
                + #"{"message":{"content":[{"type":"tool_use","id":"b","name":"Bash","input":{"description":"Build","command":"make"}}]}}"#
                + "\n" + #"{"timestamp":"\#(time)","message":{"content":[{"type":"tool_result","tool_use_id":"\#(id)"}]}}"#
        }
        XCTAssertTrue(request.wasAnswered(after: asked, log: log("2026-12-27T15:16:37.586Z", answered: "b")))
        XCTAssertFalse(request.wasAnswered(after: asked, log: log("2026-12-27T15:16:30.000Z", answered: "b")))
        // Another tool that ran at the same time.
        XCTAssertFalse(request.wasAnswered(after: asked, log: log("2026-12-27T15:16:37.586Z", answered: "a")))
    }

    func testInstallKeepsOtherSettings() throws {
        let before = data(#"{"model":"opus","hooks":{"Stop":[{"hooks":[]}],"PermissionRequest":[{"matcher":"Bash","hooks":[{"type":"command","command":"mine"}]}]}}"#)
        let installed = try ApprovalHook.settings(before, installing: true, script: script)
        XCTAssertTrue(ApprovalHook.isInstalled(in: installed, script: script))
        XCTAssertEqual(try ApprovalHook.settings(installed, installing: true, script: script), installed)
        let removed = try ApprovalHook.settings(installed, installing: false, script: script)
        XCTAssertFalse(ApprovalHook.isInstalled(in: removed, script: script))
        XCTAssertEqual(
            try JSONSerialization.jsonObject(with: removed) as? NSDictionary,
            try JSONSerialization.jsonObject(with: before) as? NSDictionary
        )
    }

    func testNeverReplacesSettingsItCannotRead() throws {
        for text in ["{ // comment\n}", "[]", #"{"hooks":[]}"#, #"{"hooks":{"PermissionRequest":{}}}"#] {
            XCTAssertThrowsError(try ApprovalHook.settings(data(text), installing: true, script: script))
        }
        let fresh = try ApprovalHook.settings(nil, installing: true, script: script)
        XCTAssertEqual(
            try JSONSerialization.jsonObject(with: ApprovalHook.settings(fresh, installing: false, script: script)) as? NSDictionary, [:]
        )
    }

    /// Runs the real script, as Claude Code would.
    func testScriptPassesOnTheAnswer() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("perch it's \(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appendingPathComponent("hook.sh")
        try ApprovalHook.script(folder: folder.path).write(to: file, atomically: true, encoding: .utf8)

        func start() throws -> (Process, Pipe) {
            let process = Process(), input = Pipe(), output = Pipe()
            process.executableURL = URL(fileURLWithPath: "/bin/sh")
            process.arguments = [file.path]
            process.standardInput = input
            process.standardOutput = output
            try process.run()
            try? input.fileHandleForWriting.write(contentsOf: data("{}"))
            try? input.fileHandleForWriting.close()
            return (process, output)
        }
        func request() throws -> URL? {
            for _ in 0..<100 {
                let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                if let found = files.first(where: { $0.pathExtension == "request" }) { return found }
                Thread.sleep(forTimeInterval: 0.05)
            }
            return nil
        }
        func finish(_ run: (Process, Pipe)) -> Data {
            let result = run.1.fileHandleForReading.readDataToEndOfFile()
            run.0.waitUntilExit()
            return result
        }

        // Perch is not running.
        XCTAssertEqual(finish(try start()), Data())

        try "\(ProcessInfo.processInfo.processIdentifier)"
            .write(to: folder.appendingPathComponent("pid"), atomically: true, encoding: .utf8)
        var run = try start()
        var asked = try XCTUnwrap(request())
        let answer = ApprovalRequest.answer(allow: true)
        try answer.write(to: asked.deletingPathExtension().appendingPathExtension("answer"), options: .atomic)
        XCTAssertEqual(finish(run), answer)
        XCTAssertFalse(FileManager.default.fileExists(atPath: asked.path))

        // Answered in the terminal, so Perch removes the request.
        run = try start()
        asked = try XCTUnwrap(request())
        try FileManager.default.removeItem(at: asked)
        XCTAssertEqual(finish(run), Data())
    }
}

final class AssistantTests: XCTestCase {
    func testClaudeCode() throws {
        XCTAssertFalse(ClaudeCode.arguments(model: "default", session: nil).contains("--model"))
        let arguments = ClaudeCode.arguments(model: "haiku", session: "abc")
        XCTAssertEqual(arguments.suffix(5), ["--model", "haiku", "--resume", "abc", "--fork-session"])
        let tools = try XCTUnwrap(arguments.firstIndex(of: "--tools"))
        XCTAssertEqual(arguments[tools + 1], "")

        var messages = [ChatMessage(role: .user, text: "Hi")]
        XCTAssertEqual(ClaudeCode.prompt(for: messages), "Hi")
        messages += [ChatMessage(role: .assistant, text: "Hello"), ChatMessage(role: .user, text: "Bye")]
        XCTAssertTrue(ClaudeCode.prompt(for: messages).contains("Me: Hi\n\nYou: Hello"))
        XCTAssertTrue(ClaudeCode.prompt(for: messages).hasSuffix("Bye"))

        XCTAssertEqual(try ClaudeCode.reply(from: data(#"{"is_error":false,"result":"heron\n"}"#)), "heron")
        XCTAssertThrowsError(try ClaudeCode.reply(from: data(#"{"is_error":true,"result":"Not logged in"}"#))) {
            XCTAssertEqual($0.localizedDescription, "Not logged in")
        }
    }

    func testOpenAI() throws {
        let list = #"{"data":[{"id":"gpt-5"},{"id":"gpt-4o-audio-preview"},{"id":"whisper-1"},{"id":"gpt-5-mini"},{"id":"gpt-5.2"},{"id":"gpt-5.2-pro"},{"id":"gpt-5-2025-08-07"},{"id":"gpt-4-0613"}]}"#
        XCTAssertEqual(try OpenAI.models(from: data(list)), ["gpt-5.2", "gpt-5", "gpt-5-mini"])
        XCTAssertEqual(try OpenAI.reply(from: data(#"{"choices":[{"message":{"content":" yes "}}]}"#)), "yes")
    }
}

final class ReviewTests: XCTestCase {
    func testAccounts() throws {
        let jira = try XCTUnwrap(ReviewAccount(service: .jira, host: " http://acme.atlassian.net/jira ", email: "a@b.c"))
        XCTAssertEqual(jira.url("/browse/A-1")?.absoluteString, "https://acme.atlassian.net/browse/A-1")
        XCTAssertEqual(jira.headers(token: "t")["Authorization"], "Basic YUBiLmM6dA==")
        XCTAssertNil(ReviewAccount(service: .jira, host: "acme.atlassian.net"))
        XCTAssertNil(ReviewAccount(service: .gitlab, host: ""))
        XCTAssertNil(ReviewAccount(service: .bitbucket, email: "a@b.c"))
        let github = try XCTUnwrap(ReviewAccount(service: .github))
        XCTAssertEqual(github.url("/x", ["q": "a+b c"])?.absoluteString, "https://api.github.com/x?q=a%2Bb%20c")
    }

    func testReadsEachService() throws {
        let gitlab = #"[{"title":"T","web_url":"https://gitlab.com/g/p/-/merge_requests/1","references":{"full":"g/p!1"},"author":{"username":"sam"}}]"#
        XCTAssertEqual(try PullRequest.fromGitLab(data(gitlab)).first?.repository, "g/p")
        let bitbucket = #"{"values":[{"title":"T","author":{"display_name":"Sam"},"links":{"html":{"href":"https://bitbucket.org/w/r/pull-requests/1"}},"destination":{"repository":{"full_name":"w/r"}}}]}"#
        XCTAssertEqual(try PullRequest.fromBitbucket(data(bitbucket)).first?.author, "Sam")
        let jira = try XCTUnwrap(ReviewAccount(service: .jira, host: "a.atlassian.net", email: "e"))
        let issues = #"{"issues":[{"key":"A-1","fields":{"summary":"Fix it","status":{"name":"To Do"}}}]}"#
        let issue = try XCTUnwrap(PullRequest.fromJira(data(issues), account: jira).first)
        XCTAssertEqual([issue.title, issue.repository, issue.author], ["Fix it", "A-1", "To Do"])
    }
}

final class ExtrasTests: XCTestCase {
    func testNotificationRecord() throws {
        let record: [String: Any] = ["app": "com.apple.MobileSMS", "req": ["titl": "Sam", "body": "Lunch?"]]
        let plist = try PropertyListSerialization.data(fromPropertyList: record, format: .binary, options: 0)
        let found = try XCTUnwrap(DeliveredNotification(id: 7, app: "a", record: plist, delivered: 0))
        XCTAssertEqual([found.title, found.text], ["Sam", "Lunch?"])
        XCTAssertNil(DeliveredNotification(id: 7, app: "a", record: data("junk"), delivered: 0))
    }

    func testProfileSchedule() {
        var profile = ModuleProfile(name: "Work", modules: [.tasks])
        XCTAssertFalse(profile.isDue(at: 10))
        profile.isScheduled = true
        XCTAssertEqual([8, 9, 16, 17].map(profile.isDue), [false, true, true, false])
        profile.startHour = 22
        profile.endHour = 6
        XCTAssertEqual([21, 22, 3, 6].map(profile.isDue), [false, true, true, false])
    }

    func testReplacingModulesKeepsCurrent() {
        var modules = ModuleSelection()
        modules.select(.notes)
        modules.replace(enabled: [.media, .notes])
        XCTAssertEqual(modules.current, .notes)
        modules.replace(enabled: [.media])
        XCTAssertEqual(modules.current, .media)
    }

    func testPhoneHealth() {
        let health = PhoneHealth(text: "Steps: 8,234\nnothing\n\nSleep: 7:10\nSteps: 1\nEmpty:")
        XCTAssertEqual(health.entries.map(\.name), ["Steps", "Sleep"])
        XCTAssertEqual(health.entries.map(\.value), ["8,234", "7:10"])
    }

    func testRelease() throws {
        let release = try AppRelease.decode(data(#"{"tag_name":"v0.10.0","html_url":"https://github.com/a/b"}"#))
        XCTAssertTrue(release.isNewer(than: "0.9.1"))
        XCTAssertFalse(release.isNewer(than: "0.10.0"))
    }

    func testMediaKeys() {
        XCTAssertEqual(MediaKey(eventData: 0x0002_0A00), .brightnessUp)
        XCTAssertNil(MediaKey(eventData: 0x0010_0A00))
        XCTAssertTrue(MediaKey.isPress(eventData: 0x0002_0A00))
        XCTAssertFalse(MediaKey.isPress(eventData: 0x0002_0B00))
        XCTAssertEqual(MediaKey.level(0.5, up: true, fine: false), 0.5625)
        XCTAssertEqual(MediaKey.level(1, up: true, fine: false), 1)
        XCTAssertEqual(MediaKey.level(0.01, up: false, fine: true), 0)
    }
}

final class LocalizedTests: XCTestCase {
    func testFillsInArguments() {
        XCTAssertEqual(localized("%@ h %@ min", "1", "5"), "1 h 5 min")
        XCTAssertEqual(localized("%2$@, %1$@", "a", "b"), "b, a")
        XCTAssertEqual(localized("100%"), "100%")
    }
}
