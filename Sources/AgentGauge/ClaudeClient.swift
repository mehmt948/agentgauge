import Foundation

enum ClaudeClient {
    static func fetch(profilePath: String, executable: String? = nil,
                      timeout: TimeInterval = 20) throws -> ClaudeSnapshot {
        guard FileManager.default.fileExists(atPath: profilePath) else {
            throw UsageError.message("This folder no longer exists")
        }
        let status = try authStatus(profilePath: profilePath,
                                    executable: try executable ?? CommandLineTool.find("claude"), timeout: timeout)
        guard let loggedIn = status["loggedIn"] as? Bool else {
            throw UsageError.message("Claude did not return sign-in status")
        }
        let cache = URL(fileURLWithPath: profilePath).appendingPathComponent("stats-cache.json")
        let stats = (try? Data(contentsOf: cache))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
        return ClaudeSnapshot(
            email: status["email"] as? String,
            plan: status["subscriptionType"] as? String,
            loggedIn: loggedIn,
            activity: stats.map { activity(stats: $0) } ?? ClaudeActivity(),
            updatedAt: Date()
        )
    }

    private static func authStatus(profilePath: String, executable: String,
                                   timeout: TimeInterval) throws -> [String: Any] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["auth", "status", "--json"]
        var environment = CommandLineTool.environment(forExecutable: executable)
        // Claude keys its Keychain entry on CLAUDE_CONFIG_DIR, so the default folder only works with it unset.
        let defaultPath = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude").standardizedFileURL.path
        let isDefault = URL(fileURLWithPath: profilePath).standardizedFileURL.path == defaultPath
        environment["CLAUDE_CONFIG_DIR"] = isDefault ? nil : profilePath
        environment["DISABLE_AUTOUPDATER"] = "1"
        process.environment = environment
        let output = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()

        // Stopping the process ends its output, which unblocks the read below.
        let watchdog = DispatchWorkItem { CommandLineTool.stop(process) }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: watchdog)
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        watchdog.cancel()

        guard let status = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageError.message("Claude did not return sign-in status")
        }
        return status
    }

    /// The seven days end at the last day the cache covers. Counting back from today would show 0 for an old cache.
    static func activity(stats: [String: Any], now: Date = Date(), calendar: Calendar = .current) -> ClaudeActivity {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        var activity = ClaudeActivity()
        activity.totalSessions = stats["totalSessions"] as? Int
        activity.totalMessages = stats["totalMessages"] as? Int
        activity.computedThrough = (stats["lastComputedDate"] as? String).flatMap(formatter.date(from:))
        if let days = stats["dailyModelTokens"] as? [[String: Any]] {
            let lastDay = activity.computedThrough ?? calendar.startOfDay(for: now)
            let firstDay = calendar.date(byAdding: .day, value: -6, to: lastDay) ?? lastDay
            activity.sevenDayTokens = days.reduce(0) { total, day in
                guard let date = (day["date"] as? String).flatMap(formatter.date(from:)),
                      date >= firstDay, date <= lastDay,
                      let models = day["tokensByModel"] as? [String: Any] else { return total }
                return total + models.values.reduce(0) { $0 + ($1 as? Int ?? 0) }
            }
        }
        return activity
    }
}
