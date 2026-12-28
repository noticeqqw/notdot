import Combine
import FinderSync

@MainActor
final class FinderSettings: ObservableObject {
    @Published private(set) var enabled = false
    @Published private(set) var changing = false
    @Published private(set) var needsSettings = false

    func refresh() {
        let current = FIFinderSyncController.isExtensionEnabled
        if enabled != current {
            enabled = current
            needsSettings = false
        }
    }

    func setEnabled(_ requested: Bool) {
        guard !changing, let id = Bundle.main.bundleIdentifier else { return }
        changing = true
        needsSettings = false
        Task {
            defer { changing = false }
            let success = await Task.detached {
                let task = Process()
                task.executableURL = URL(fileURLWithPath: "/usr/bin/pluginkit")
                task.arguments = ["-e", requested ? "use" : "ignore", "-i", id + ".Finder"]
                do {
                    try task.run()
                    task.waitUntilExit()
                    return task.terminationStatus == 0
                } catch {
                    return false
                }
            }.value
            if success {
                for _ in 0..<10 {
                    if FIFinderSyncController.isExtensionEnabled == requested { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
            refresh()
            needsSettings = enabled != requested
        }
    }
}
