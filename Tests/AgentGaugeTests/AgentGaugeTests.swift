import XCTest
@testable import AgentGauge

/// Uses temporary folders and fake CLIs only; never the real profiles.
final class AgentGaugeTests: XCTestCase {
    private var temp: URL!

    override func setUpWithError() throws {
        temp = FileManager.default.temporaryDirectory.appendingPathComponent("agentgauge-tests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: temp)
    }

    private func write(_ text: String, to path: String, executable: Bool = false) throws -> String {
        let url = temp.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
        if executable {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
        return url.path
    }

    private func assertFails(_ expected: String, file: StaticString = #filePath, line: UInt = #line,
                             _ body: () throws -> Void) {
        XCTAssertThrowsError(try body(), file: file, line: line) {
            XCTAssertEqual($0.localizedDescription, expected, file: file, line: line)
        }
    }

    // MARK: Codex

    func testParsesBuckets() throws {
        let json = """
        {"ordinaryUsageAllowed": true, "rateLimitsByLimitId": {
          "codex": {"primary": {"usedPercent": 42, "windowDurationMins": 300, "resetsAt": 1800000000},
                    "secondary": {"usedPercent": 7.6, "windowDurationMins": 10080},
                    "credits": {"hasCredits": true, "unlimited": false, "balance": "12.3456"}},
          "broken": null,
          "other": {"limitName": "Other model", "primary": null}}}
        """
        let usage = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        let account = ["account": ["type": "chatgpt", "email": "user@example.com", "planType": "plus"]]
        let snapshot = CodexClient.parse(account: account, usage: usage)
        XCTAssertEqual(snapshot.email, "user@example.com")
        XCTAssertEqual(snapshot.plan, "plus")
        XCTAssertEqual(snapshot.credits, "12.35")
        XCTAssertEqual(snapshot.ordinaryUsageAllowed, true)
        XCTAssertEqual(snapshot.buckets.map(\.title), ["Codex", "Other model"])
        let windows = snapshot.buckets[0].windows
        XCTAssertEqual(windows.map(\.title), ["5 hours", "1 week"])
        XCTAssertEqual(windows.map(\.usedPercent), [42, 8])
        XCTAssertEqual(windows[0].resetsAt, Date(timeIntervalSince1970: 1_800_000_000))
        XCTAssertNil(windows[1].resetsAt)
    }

    func testFallsBackToSingleBucket() {
        let usage = ["rateLimits": ["primary": ["usedPercent": 5]]]
        let snapshot = CodexClient.parse(account: [:], usage: usage)
        XCTAssertEqual(snapshot.buckets.map(\.id), ["codex"])
        XCTAssertEqual(snapshot.buckets[0].windows[0].title, "Primary")
    }

    func testFormatsCreditsAndWindows() {
        XCTAssertEqual(CodexClient.formatCredits("1234"), "1234")
        XCTAssertEqual(CodexClient.formatCredits("n/a"), "n/a")
        XCTAssertEqual(CodexClient.windowTitle(minutes: 1_440), "1 day")
        XCTAssertEqual(CodexClient.windowTitle(minutes: 45), "45 min")
        XCTAssertNil(CodexClient.windowTitle(minutes: 0))
    }

    func testInboxHandlesSplitLinesAndServerRequests() throws {
        let inbox = ResponseInbox()
        inbox.append(Data(#"{"id":1,"method":"server/request"}"#.utf8) + Data("\n{\"id\":1,\"res".utf8))
        inbox.append(Data("ult\":{\"ok\":true}}\n{\"id\":2,\"error\":{\"message\":\"nope\"}}\n".utf8))
        XCTAssertEqual(try inbox.result(for: 1, timeout: 1)["ok"] as? Bool, true)
        assertFails("nope") { _ = try inbox.result(for: 2, timeout: 1) }
        assertFails("Codex did not respond in time") { _ = try inbox.result(for: 3, timeout: 0.05) }
    }

    private func fakeCodex(account: String) throws -> String {
        try write("""
        #!/bin/sh
        while read -r line; do
          case "$line" in
            *'"id":1'*) echo '{"id":1,"result":{}}' ;;
            *'"id":2'*) echo '{"id":2,"result":{"account":\(account)}}' ;;
            *'"id":3'*) echo '{"id":3,"result":{"rateLimits":{"primary":{"usedPercent":9}}}}' ;;
          esac
        done
        """, to: "bin/codex", executable: true)
    }

    func testFetchesFromCodex() throws {
        let codex = try fakeCodex(account: #"{"type":"chatgpt","email":"user@example.com","planType":"pro"}"#)
        let snapshot = try CodexClient.fetch(profilePath: temp.path, executable: codex, timeout: 5)
        XCTAssertEqual(snapshot.plan, "pro")
        XCTAssertEqual(snapshot.buckets.first?.windows.first?.usedPercent, 9)
    }

    func testReportsMissingPlanAccount() throws {
        let signedOut = try fakeCodex(account: "null")
        assertFails("Not signed in to Codex in this folder") {
            _ = try CodexClient.fetch(profilePath: temp.path, executable: signedOut, timeout: 5)
        }
        let apiKey = try fakeCodex(account: #"{"type":"apiKey"}"#)
        assertFails("This profile doesn't use a ChatGPT sign-in, so it has no plan limits") {
            _ = try CodexClient.fetch(profilePath: temp.path, executable: apiKey, timeout: 5)
        }
    }

    func testCodexExitingEarlyFailsQuickly() throws {
        let codex = try write("#!/bin/sh\nexit 1\n", to: "bin/codex", executable: true)
        let start = Date()
        for _ in 0..<5 {
            assertFails("Codex exited without responding") {
                _ = try CodexClient.fetch(profilePath: temp.path, executable: codex)
            }
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    // MARK: Claude

    func testSevenDaysEndAtLastComputedDay() throws {
        let stats: [String: Any] = [
            "lastComputedDate": "2026-01-10", "totalSessions": 3, "totalMessages": 40,
            "dailyModelTokens": [
                ["date": "2026-01-03", "tokensByModel": ["a": 1_000]],
                ["date": "2026-01-04", "tokensByModel": ["a": 10, "b": 5]],
                ["date": "2026-01-10", "tokensByModel": ["a": 1]],
            ] as [[String: Any]],
        ]
        let activity = ClaudeClient.activity(stats: stats)
        XCTAssertEqual(activity.sevenDayTokens, 16)
        XCTAssertEqual(activity.totalSessions, 3)
        XCTAssertNotNil(activity.computedThrough)
    }

    func testFetchesFromClaude() throws {
        let claude = try write("""
        #!/bin/sh
        echo "{\\"loggedIn\\":true,\\"email\\":\\"$CLAUDE_CONFIG_DIR\\",\\"subscriptionType\\":\\"max\\"}"
        """, to: "bin/claude", executable: true)
        let snapshot = try ClaudeClient.fetch(profilePath: temp.path, executable: claude, timeout: 5)
        XCTAssertTrue(snapshot.loggedIn)
        XCTAssertEqual(snapshot.email, temp.path)
        XCTAssertEqual(snapshot.activity, ClaudeActivity())
    }

    func testHangingClaudeTimesOut() throws {
        let claude = try write("#!/bin/sh\nexec sleep 30\n", to: "bin/claude", executable: true)
        let start = Date()
        assertFails("Claude did not return sign-in status") {
            _ = try ClaudeClient.fetch(profilePath: temp.path, executable: claude, timeout: 0.3)
        }
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
    }

    // MARK: Profiles and CLI lookup

    func testDiscoversProfiles() throws {
        _ = try write("{}", to: ".codex/config.toml")
        _ = try write("{}", to: ".codex_work/auth.json")
        _ = try write("{}", to: ".codex_no_sign_in/config.toml")
        _ = try write("{}", to: ".claude/settings.json")
        _ = try write("{}", to: ".claude-work/.claude.json")
        _ = try write("{}", to: ".claude.json")
        XCTAssertEqual(UsageStore.discoverProfiles(in: temp).map(\.folderName),
                       [".codex", ".codex_work", ".claude", ".claude-work"])
    }

    @MainActor func testRemovedProfileStaysRemoved() throws {
        _ = try write("{}", to: ".codex/auth.json")
        let suite = "agentgauge-tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = UsageStore(defaults: defaults, home: temp)
        XCTAssertEqual(store.profiles.count, 1)
        store.remove(store.profiles[0])
        XCTAssertEqual(UsageStore(defaults: defaults, home: temp).profiles, [])
    }

    func testFindsExecutables() throws {
        let nvm = ".nvm/versions/node"
        _ = try write("", to: "\(nvm)/v9.0.0/bin/codex", executable: true)
        let newest = try write("", to: "\(nvm)/v22.1.0/bin/codex", executable: true)
        _ = try write("", to: ".local/bin/codex") // not executable
        let directories = CommandLineTool.searchDirectories(environment: ["PATH": "/usr/bin:relative"], home: temp.path)
        XCTAssertEqual(directories.first, "/usr/bin")
        XCTAssertFalse(directories.contains("relative"))
        XCTAssertEqual(try CommandLineTool.find("codex", in: directories.filter { $0.hasPrefix(temp.path) }), newest)
        assertFails("The codex command was not found. Install it, then refresh.") {
            _ = try CommandLineTool.find("codex", in: [])
        }
    }
}
