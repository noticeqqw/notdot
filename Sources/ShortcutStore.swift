import Combine
import Foundation

enum ShortcutCommand: Hashable {
    case screenshot, clipboard, window(WindowPlacement)

    static let windows = WindowPlacement.allCases.map(Self.window)
    static let all: [Self] = [.screenshot, .clipboard] + windows

    var defaultsKey: String {
        switch self {
        case .screenshot: "screenshotKeys"
        case .clipboard: "clipboardKeys"
        case .window(let placement): placement.defaultsKey
        }
    }

    var original: KeyCombo {
        switch self {
        case .screenshot: .screenshot
        case .clipboard: .clipboard
        case .window(let placement): KeyCombo(code: placement.key.code, modifiers: WindowPlacement.modifiers)
        }
    }
}

@MainActor
final class ShortcutStore: ObservableObject {
    private let defaults: UserDefaults
    @Published private var bindings: [ShortcutCommand: GlobalShortcut]
    @Published private(set) var unavailable: Set<ShortcutCommand> = []

    init(defaults: UserDefaults = .standard, perform: @escaping (ShortcutCommand) -> Void) {
        self.defaults = defaults
        bindings = Dictionary(uniqueKeysWithValues: ShortcutCommand.all.map { command in
            let combo = KeyCombo.load(command.defaultsKey, fallback: command.original, from: defaults)
            return (command, GlobalShortcut(combo) { perform(command) })
        })
    }

    func combo(for command: ShortcutCommand) -> KeyCombo {
        bindings[command]?.combo ?? command.original
    }

    func setActive(_ active: Bool, for command: ShortcutCommand) {
        guard let shortcut = bindings[command] else { return }
        let failed = active && !shortcut.register()
        if !active { shortcut.unregister() }
        guard failed != unavailable.contains(command) else { return }
        if failed { unavailable.insert(command) }
        else { unavailable.remove(command) }
    }

    func assign(_ combo: KeyCombo, to command: ShortcutCommand) -> Bool {
        guard let current = bindings[command] else { return false }
        let retry = unavailable.contains(command)
        if current.combo == combo && !retry { return true }
        guard !bindings.contains(where: { $0.key != command && $0.value.combo == combo }),
              let next = current.replacing(with: combo, enabled: current.isRegistered || retry)
        else { return false }
        bindings[command] = next
        defaults.set([combo.code, combo.modifiers], forKey: command.defaultsKey)
        if retry { unavailable.remove(command) }
        return true
    }

    func stop() {
        for command in ShortcutCommand.all { setActive(false, for: command) }
    }
}
