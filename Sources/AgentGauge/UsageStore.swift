import AppKit
import SwiftUI

@MainActor final class UsageStore: ObservableObject {
    @Published private(set) var profiles: [Profile]
    @Published private(set) var snapshots: [String: ProviderSnapshot] = [:]
    @Published private(set) var errors: [String: String] = [:]
    @Published private(set) var loading: Set<String> = []

    private static let profilesKey = "profiles"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, home: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.defaults = defaults
        if let saved = defaults.data(forKey: Self.profilesKey),
           let decoded = try? JSONDecoder().decode([Profile].self, from: saved) {
            profiles = decoded
        } else {
            profiles = Self.discoverProfiles(in: home)
            save()
        }
    }

    /// The default folders, plus any `~/.codex*` / `~/.claude*` folder that holds a sign-in.
    nonisolated static func discoverProfiles(in home: URL) -> [Profile] {
        let files = FileManager.default
        let names = ((try? files.contentsOfDirectory(atPath: home.path)) ?? []).sorted()
        return Provider.allCases.flatMap { provider -> [Profile] in
            let folder = ".\(provider.rawValue)"
            let signInFile = provider == .codex ? "auth.json" : ".claude.json"
            return names.filter { $0.hasPrefix(folder) }.compactMap { name in
                let path = home.appendingPathComponent(name).path
                var isDirectory: ObjCBool = false
                guard files.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue,
                      name == folder || files.fileExists(atPath: path + "/" + signInFile) else { return nil }
                return Profile(provider: provider, path: path)
            }
        }
    }

    private func save() {
        defaults.set(try? JSONEncoder().encode(profiles), forKey: Self.profilesKey)
    }

    func refreshAll() { profiles.forEach(refresh) }

    func refresh(_ profile: Profile) {
        guard loading.insert(profile.id).inserted else { return }
        errors[profile.id] = nil
        // The clients block while they wait for a CLI, so keep them off the cooperative thread pool.
        DispatchQueue.global(qos: .userInitiated).async {
            let result = Result { () throws -> ProviderSnapshot in
                switch profile.provider {
                case .codex: return .codex(try CodexClient.fetch(profilePath: profile.path))
                case .claude: return .claude(try ClaudeClient.fetch(profilePath: profile.path))
                }
            }
            DispatchQueue.main.async { self.finish(profile, result) }
        }
    }

    private func finish(_ profile: Profile, _ result: Result<ProviderSnapshot, Error>) {
        loading.remove(profile.id)
        guard profiles.contains(profile) else { return } // removed while loading
        switch result {
        case .success(let snapshot): snapshots[profile.id] = snapshot
        case .failure(let error): errors[profile.id] = error.localizedDescription
        }
    }

    func addFolder(provider: Provider) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true // profile folders start with a dot
        panel.directoryURL = FileManager.default.homeDirectoryForCurrentUser
        panel.prompt = "Add \(provider.title) Profile"
        if panel.runModal() == .OK, let url = panel.url {
            add(Profile(provider: provider, path: url.standardizedFileURL.path))
        }
    }

    private func add(_ profile: Profile) {
        guard !profiles.contains(profile) else { return }
        profiles.append(profile)
        save()
        refresh(profile)
    }

    func remove(_ profile: Profile) {
        profiles.removeAll { $0 == profile }
        snapshots[profile.id] = nil
        errors[profile.id] = nil
        save()
    }
}
