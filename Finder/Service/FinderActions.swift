import AppKit

enum FinderActions {
    static func directory(path: String, isItem: Bool) throws -> URL {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { throw CocoaError(.fileReadInvalidFileName) }
        let url = URL(fileURLWithPath: path, isDirectory: !isItem)
        let info = try url.resourceValues(forKeys: [.isDirectoryKey, .isPackageKey, .isSymbolicLinkKey])
        if isItem && (info.isDirectory != true || info.isPackage == true || info.isSymbolicLink == true) {
            return url.deletingLastPathComponent()
        }
        guard info.isDirectory == true, info.isSymbolicLink != true else { throw CocoaError(.fileReadUnknown) }
        return URL(fileURLWithPath: path, isDirectory: true)
    }

    static func openTerminal(in directory: URL, reply: @escaping (String?) -> Void) {
        let workspace = NSWorkspace.shared
        guard let app = workspace.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            reply("Не удалось найти приложение «Терминал».")
            return
        }
        workspace.open([directory], withApplicationAt: app, configuration: .init()) { _, error in
            reply(error?.localizedDescription)
        }
    }
}
