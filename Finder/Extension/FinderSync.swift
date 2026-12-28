import AppKit
import FinderSync

final class FinderSync: FIFinderSync {
    private let controller = FIFinderSyncController.default()

    override init() {
        super.init()
        updateVolumes()
        let center = NSWorkspace.shared.notificationCenter
        for event in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification,
                      NSWorkspace.didRenameVolumeNotification] {
            center.addObserver(self, selector: #selector(updateVolumes), name: event, object: nil)
        }
    }

    @objc private func updateVolumes() {
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: nil,
                                                            options: .skipHiddenVolumes) ?? []
        controller.directoryURLs = Set(volumes + [URL(fileURLWithPath: "/", isDirectory: true)])
    }

    private func context(background: Bool) -> FinderContext? {
        FinderContext(background: background, target: controller.targetedURL(),
                      selection: background ? [] : controller.selectedItemURLs() ?? [])
    }

    override func menu(for kind: FIMenuKind) -> NSMenu? {
        guard kind == .contextualMenuForContainer || kind == .contextualMenuForItems else { return nil }
        let background = kind == .contextualMenuForContainer
        guard let context = context(background: background) else { return nil }
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ selector: Selector?, to parent: NSMenu,
                 format: Int = 0) -> NSMenuItem {
            let item = parent.addItem(withTitle: title, action: selector, keyEquivalent: "")
            item.image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(paletteColors: [.labelColor]))
            // Finder forwards the integer tag to the action across processes.
            item.tag = format * 2 + (background ? 1 : 0)
            return item
        }
        _ = add("Скопировать путь", "square.on.square", #selector(copyPath(_:)), to: menu)
        guard context.target != nil else { return menu }
        _ = add("Открыть в новом терминале", "terminal", #selector(openTerminal(_:)), to: menu)
        let create = add("Создать новый файл", "plus.square", nil, to: menu)
        let types = NSMenu()
        create.submenu = types
        for (index, type) in NewFile.allCases.enumerated() {
            _ = add(type.title, type.symbol, #selector(createFile(_:)), to: types, format: index)
        }
        return menu
    }

    @objc private func copyPath(_ sender: NSMenuItem) {
        guard let context = context(background: sender.tag == 1) else { return }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(context.paths, forType: .string)
    }

    @objc private func openTerminal(_ sender: NSMenuItem) {
        perform("terminal", background: sender.tag == 1)
    }

    @objc private func createFile(_ sender: NSMenuItem) {
        let index = sender.tag / 2
        guard NewFile.allCases.indices.contains(index) else { return }
        perform(NewFile.allCases[index].rawValue, background: sender.tag % 2 == 1)
    }

    private func perform(_ action: String, background: Bool) {
        guard let target = context(background: background)?.target,
              let bundleID = Bundle.main.bundleIdentifier else { return }
        let connection = NSXPCConnection(serviceName: bundleID + ".Actions")
        connection.remoteObjectInterface = NSXPCInterface(with: FinderCommand.self)
        connection.resume()
        let proxy = connection.remoteObjectProxyWithErrorHandler { error in
            connection.invalidate()
            Self.showError(error.localizedDescription)
        }
        guard let service = proxy as? FinderCommand else {
            connection.invalidate()
            Self.showError("Служба команд Finder недоступна.")
            return
        }
        service.perform(action, path: target.url.path, isItem: target.isItem) { message in
            connection.invalidate()
            if let message { Self.showError(message) }
        }
    }

    private static func showError(_ message: String) {
        DispatchQueue.main.async {
            let alert = NSAlert()
            alert.messageText = "Не удалось выполнить команду Finder"
            alert.informativeText = message
            alert.runModal()
        }
    }
}
