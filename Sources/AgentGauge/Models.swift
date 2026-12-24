import Foundation

enum Provider: String, Codable, CaseIterable {
    case codex, claude

    var title: String { rawValue.capitalized }
}

/// A configuration folder of one of the CLIs, e.g. `~/.codex`.
struct Profile: Identifiable, Codable, Hashable {
    let provider: Provider
    let path: String
    var id: String { "\(provider.rawValue):\(path)" }
    var folderName: String { URL(fileURLWithPath: path).lastPathComponent }
}

struct UsageWindow: Identifiable {
    let id: String
    let title: String
    let usedPercent: Int?
    let resetsAt: Date?
}

struct UsageBucket: Identifiable {
    let id: String
    let title: String
    let windows: [UsageWindow]
}

struct CodexSnapshot {
    let email: String?
    let plan: String?
    let buckets: [UsageBucket]
    let credits: String?
    let ordinaryUsageAllowed: Bool?
    let updatedAt: Date
}

/// Totals from Claude Code's `stats-cache.json`.
struct ClaudeActivity: Equatable {
    var sevenDayTokens: Int?
    var totalSessions: Int?
    var totalMessages: Int?
    /// Last day covered by the cache. Claude Code only updates the file now and then.
    var computedThrough: Date?
}

struct ClaudeSnapshot {
    let email: String?
    let plan: String?
    let loggedIn: Bool
    let activity: ClaudeActivity
    let updatedAt: Date
}

enum ProviderSnapshot {
    case codex(CodexSnapshot)
    case claude(ClaudeSnapshot)

    var email: String? {
        switch self {
        case .codex(let value): return value.email
        case .claude(let value): return value.email
        }
    }

    var plan: String? {
        switch self {
        case .codex(let value): return value.plan
        case .claude(let value): return value.plan
        }
    }

    var updatedAt: Date {
        switch self {
        case .codex(let value): return value.updatedAt
        case .claude(let value): return value.updatedAt
        }
    }
}

enum UsageError: LocalizedError {
    case message(String)

    var errorDescription: String? {
        switch self {
        case .message(let text): return text
        }
    }
}
