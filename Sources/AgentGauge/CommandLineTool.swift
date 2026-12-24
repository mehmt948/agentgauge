import Foundation

/// Finds and launches the provider CLIs. Apps opened from Finder get a minimal `PATH`, so the usual
/// install locations are searched as well.
enum CommandLineTool {
    static func searchDirectories(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        home: String = FileManager.default.homeDirectoryForCurrentUser.path
    ) -> [String] {
        var directories = (environment["PATH"] ?? "").split(separator: ":").map(String.init)
        directories += [
            home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin",
            home + "/.npm-global/bin", home + "/.bun/bin", home + "/.volta/bin",
        ]
        let nvm = home + "/.nvm/versions/node"
        let versions = (try? FileManager.default.contentsOfDirectory(atPath: nvm)) ?? []
        directories += versions
            .sorted { $0.compare($1, options: .numeric) == .orderedDescending }
            .map { "\(nvm)/\($0)/bin" }
        directories += ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        var seen = Set<String>()
        return directories.filter { $0.hasPrefix("/") && seen.insert($0).inserted }
    }

    static func find(_ name: String, in directories: [String] = searchDirectories()) throws -> String {
        for directory in directories {
            let path = directory + "/" + name
            var isDirectory: ObjCBool = false
            if FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory), !isDirectory.boolValue,
               FileManager.default.isExecutableFile(atPath: path) {
                return path
            }
        }
        throw UsageError.message("The \(name) command was not found. Install it, then refresh.")
    }

    /// The current environment with a `PATH` that also works for CLIs that are `node` scripts.
    static func environment(forExecutable path: String) -> [String: String] {
        var environment = ProcessInfo.processInfo.environment
        let own = URL(fileURLWithPath: path).deletingLastPathComponent().path
        environment["PATH"] = ([own] + searchDirectories().filter { $0 != own }).joined(separator: ":")
        return environment
    }

    /// Asks the process to exit, and kills it if it hasn't after `grace` seconds.
    static func stop(_ process: Process, grace: TimeInterval = 2) {
        guard process.isRunning else { return }
        process.terminate()
        let deadline = Date().addingTimeInterval(grace)
        while process.isRunning, Date() < deadline { usleep(20_000) }
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
    }
}
