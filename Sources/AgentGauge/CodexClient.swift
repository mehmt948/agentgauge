import Foundation

/// Collects newline-delimited JSON-RPC responses from the app-server.
final class ResponseInbox: @unchecked Sendable {
    private let condition = NSCondition()
    private var buffer = Data()
    private var responses: [Int: [String: Any]] = [:]
    private var closed = false

    func append(_ data: Data) {
        condition.lock()
        defer { condition.unlock() }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 10) {
            let line = Data(buffer[..<newline])
            buffer.removeSubrange(...newline)
            // Messages with a "method" are notifications or requests from the server, whose IDs may match ours.
            if let object = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
               object["method"] == nil, let id = object["id"] as? Int {
                responses[id] = object
            }
        }
        condition.broadcast()
    }

    /// Call when the process closes its output, so waiting callers fail right away.
    func close() {
        condition.lock()
        closed = true
        condition.broadcast()
        condition.unlock()
    }

    func result(for id: Int, timeout: TimeInterval = 20) throws -> [String: Any] {
        condition.lock()
        defer { condition.unlock() }
        let deadline = Date().addingTimeInterval(timeout)
        while responses[id] == nil {
            if closed { throw UsageError.message("Codex exited without responding") }
            if !condition.wait(until: deadline), responses[id] == nil {
                throw UsageError.message("Codex did not respond in time")
            }
        }
        let response = responses.removeValue(forKey: id) ?? [:]
        if let error = response["error"] as? [String: Any] {
            throw UsageError.message(error["message"] as? String ?? "Codex returned an error")
        }
        guard let result = response["result"] as? [String: Any] else {
            throw UsageError.message("Codex returned an unreadable response")
        }
        return result
    }
}

enum CodexClient {
    static func fetch(profilePath: String, executable: String? = nil,
                      timeout: TimeInterval = 20) throws -> CodexSnapshot {
        guard FileManager.default.fileExists(atPath: profilePath) else {
            throw UsageError.message("This folder no longer exists")
        }
        let executable = try executable ?? CommandLineTool.find("codex")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["app-server", "--listen", "stdio://"]
        var environment = CommandLineTool.environment(forExecutable: executable)
        environment["CODEX_HOME"] = profilePath
        process.environment = environment
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        // Writing to a process that has already exited must throw instead of killing the app with SIGPIPE.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)

        let inbox = ResponseInbox()
        output.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                inbox.close()
            } else {
                inbox.append(data)
            }
        }

        do {
            try process.run()
        } catch {
            output.fileHandleForReading.readabilityHandler = nil
            throw error
        }
        defer {
            output.fileHandleForReading.readabilityHandler = nil
            try? input.fileHandleForWriting.close()
            CommandLineTool.stop(process)
        }

        func send(_ message: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: message)
            data.append(10)
            do {
                try input.fileHandleForWriting.write(contentsOf: data)
            } catch {
                throw UsageError.message("Codex exited without responding")
            }
        }

        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        try send(["id": 1, "method": "initialize", "params": [
            "clientInfo": ["name": "agentgauge", "title": "AgentGauge", "version": version],
        ]])
        _ = try inbox.result(for: 1, timeout: timeout)
        try send(["method": "initialized", "params": [String: String]()])
        try send(["id": 2, "method": "account/read", "params": ["refreshToken": false]])
        let account = try inbox.result(for: 2, timeout: timeout)
        try requirePlanAccount(account)
        try send(["id": 3, "method": "account/rateLimits/read", "params": ["excludeResetCreditDetails": true]])
        return parse(account: account, usage: try inbox.result(for: 3, timeout: timeout))
    }

    /// Only ChatGPT sign-ins have plan limits.
    static func requirePlanAccount(_ response: [String: Any]) throws {
        guard let account = response["account"] as? [String: Any] else {
            throw UsageError.message("Not signed in to Codex in this folder")
        }
        if let type = account["type"] as? String, type != "chatgpt" {
            throw UsageError.message("This profile doesn't use a ChatGPT sign-in, so it has no plan limits")
        }
    }

    static func parse(account: [String: Any], usage: [String: Any], now: Date = Date()) -> CodexSnapshot {
        let accountInfo = account["account"] as? [String: Any] ?? [:]
        // Cast per entry, so that one unexpected value doesn't hide the other limits.
        var rawBuckets = (usage["rateLimitsByLimitId"] as? [String: Any] ?? [:])
            .compactMapValues { $0 as? [String: Any] }
        if rawBuckets.isEmpty, let single = usage["rateLimits"] as? [String: Any] {
            rawBuckets["codex"] = single
        }
        let buckets = rawBuckets.sorted { $0.key < $1.key }.map { key, bucket -> UsageBucket in
            let name = bucket["limitName"] as? String ?? ""
            let windows = ["primary", "secondary"].compactMap { windowKey -> UsageWindow? in
                guard let value = bucket[windowKey] as? [String: Any] else { return nil }
                return UsageWindow(
                    id: windowKey,
                    title: windowTitle(minutes: value["windowDurationMins"] as? Int) ?? windowKey.capitalized,
                    usedPercent: (value["usedPercent"] as? NSNumber).map { Int($0.doubleValue.rounded()) },
                    resetsAt: (value["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
                )
            }
            return UsageBucket(id: key, title: name.isEmpty ? key.capitalized : name, windows: windows)
        }
        let mainBucket = rawBuckets["codex"] ?? buckets.first.flatMap { rawBuckets[$0.id] }
        let credits = mainBucket?["credits"] as? [String: Any]
        return CodexSnapshot(
            email: accountInfo["email"] as? String,
            plan: accountInfo["planType"] as? String ?? mainBucket?["planType"] as? String,
            buckets: buckets,
            credits: credits?["unlimited"] as? Bool == true
                ? "Unlimited" : (credits?["balance"] as? String).map(formatCredits),
            ordinaryUsageAllowed: usage["ordinaryUsageAllowed"] as? Bool,
            updatedAt: now
        )
    }

    static func windowTitle(minutes: Int?) -> String? {
        guard let minutes, minutes > 0 else { return nil }
        for (size, unit) in [(10_080, "week"), (1_440, "day"), (60, "hour")] where minutes % size == 0 {
            let count = minutes / size
            return "\(count) \(unit)\(count == 1 ? "" : "s")"
        }
        return "\(minutes) min"
    }

    /// At most two decimals; text that isn't a number is shown as it is.
    static func formatCredits(_ raw: String) -> String {
        let locale = Locale(identifier: "en_US_POSIX")
        guard let value = Decimal(string: raw, locale: locale) else { return raw }
        return value.formatted(.number.precision(.fractionLength(0...2)).grouping(.never).locale(locale))
    }
}
