import SwiftUI

struct ProfileCard: View {
    let profile: Profile
    let snapshot: ProviderSnapshot?
    let error: String?
    let loading: Bool
    let refresh: () -> Void
    let remove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            if loading { ProgressView().controlSize(.small) }
            if let error { Text(error).foregroundStyle(.red).font(.callout) }
            switch snapshot {
            case .codex(let value): CodexDetails(snapshot: value)
            case .claude(let value): ClaudeDetails(snapshot: value)
            case nil: EmptyView()
            }
            if let snapshot {
                Text("Updated \(snapshot.updatedAt.formatted(date: .omitted, time: .shortened))")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.35), in: RoundedRectangle(cornerRadius: 12))
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 3) {
                Text(profile.provider.title).font(.caption).bold().foregroundStyle(.secondary)
                Text(snapshot?.email ?? profile.folderName).font(.headline)
                Text((profile.path as NSString).abbreviatingWithTildeInPath)
                    .font(.caption).foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            Spacer()
            if let plan = snapshot?.plan {
                Text(plan.replacingOccurrences(of: "_", with: " ").capitalized).foregroundStyle(.secondary)
            }
            Button(action: refresh) { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).disabled(loading)
                .help("Refresh").accessibilityLabel("Refresh")
            Button(action: remove) { Image(systemName: "xmark") }
                .buttonStyle(.borderless)
                .help("Remove from this list (keeps the folder)").accessibilityLabel("Remove from this list")
        }
    }
}

private struct CodexDetails: View {
    let snapshot: CodexSnapshot

    var body: some View {
        if snapshot.ordinaryUsageAllowed == false {
            Text("Included usage is currently unavailable").foregroundStyle(.orange).font(.callout)
        }
        if snapshot.buckets.isEmpty {
            Text("No usage data returned").foregroundStyle(.secondary)
        }
        ForEach(snapshot.buckets) { bucket in
            VStack(alignment: .leading, spacing: 8) {
                Text(bucket.title).font(.subheadline).bold()
                ForEach(bucket.windows) { window in
                    HStack {
                        Text(window.title).frame(width: 76, alignment: .leading)
                        ProgressView(value: Double(min(max(window.usedPercent ?? 0, 0), 100)), total: 100)
                        Text(window.usedPercent.map { "\($0)% used" } ?? "—")
                            .frame(width: 80, alignment: .trailing)
                    }
                    .font(.callout)
                    if let reset = window.resetsAt {
                        Text("Resets \(reset.formatted(date: .abbreviated, time: .shortened))")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        if let credits = snapshot.credits { Text("Credits: \(credits)").font(.callout) }
    }
}

private struct ClaudeDetails: View {
    let snapshot: ClaudeSnapshot

    private var activity: ClaudeActivity { snapshot.activity }

    var body: some View {
        Text(snapshot.loggedIn ? "Signed in" : "Not signed in")
            .font(.callout)
            .foregroundStyle(snapshot.loggedIn ? Color.primary : Color.orange)
        Text("Local activity").font(.subheadline).bold()
        if let tokens = activity.sevenDayTokens {
            if let through = activity.computedThrough {
                Text("7 days to \(through.formatted(date: .abbreviated, time: .omitted)): \(tokens.formatted()) tokens")
            } else {
                Text("Last 7 days: \(tokens.formatted()) tokens")
            }
        }
        if let sessions = activity.totalSessions, let messages = activity.totalMessages {
            Text("All time: \(sessions.formatted()) sessions · \(messages.formatted()) messages")
        }
        if activity.sevenDayTokens == nil && activity.totalSessions == nil {
            Text("No local activity data available").foregroundStyle(.secondary)
        }
        Link("View live plan limits", destination: URL(string: "https://claude.ai/settings/usage")!)
        Text("Claude Code updates these totals only occasionally, and they may include earlier accounts.")
            .font(.caption).foregroundStyle(.secondary)
    }
}

enum ProviderFilter: String, CaseIterable {
    case all, codex, claude

    var title: String { rawValue.capitalized }

    func includes(_ profile: Profile) -> Bool {
        self == .all || rawValue == profile.provider.rawValue
    }
}

struct ContentView: View {
    @StateObject private var store = UsageStore()
    @State private var filter: ProviderFilter = .all

    private var visibleProfiles: [Profile] {
        store.profiles.filter { filter.includes($0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text("Codex limits and Claude activity in one place")
                    .foregroundStyle(.secondary)
                Spacer()
                Menu("Add Profile") {
                    ForEach(Provider.allCases, id: \.self) { provider in
                        Button(provider.title) { store.addFolder(provider: provider) }
                    }
                }
                .fixedSize()
                Button("Refresh", action: store.refreshAll).keyboardShortcut("r")
            }
            Picker("Provider", selection: $filter) {
                ForEach(ProviderFilter.allCases, id: \.self) { option in
                    Text(option.title).tag(option)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 320)
            if store.profiles.isEmpty {
                Text("Add a Codex or Claude profile folder to get started.")
                    .foregroundStyle(.secondary)
            } else if visibleProfiles.isEmpty {
                Text("No \(filter.title) profiles added.").foregroundStyle(.secondary)
            }
            ScrollView {
                LazyVStack(spacing: 12) {
                    ForEach(visibleProfiles) { profile in
                        ProfileCard(profile: profile, snapshot: store.snapshots[profile.id],
                                    error: store.errors[profile.id], loading: store.loading.contains(profile.id),
                                    refresh: { store.refresh(profile) }, remove: { store.remove(profile) })
                    }
                }
            }
            Text("Codex percentages are plan limits. Claude tokens are local activity, not plan limits or billing.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(minWidth: 540, minHeight: 420)
        .onAppear { store.refreshAll() }
    }
}
