import Carbon.HIToolbox
import Foundation

@main
struct GlobalShortcutTests {
    @MainActor static func main() {
        precondition(KeyCombo.screenshot.label == "⇧⌘4")
        precondition(KeyCombo.clipboard.label == "⇧⌘V")
        let combo = KeyCombo.recorded(code: kVK_ANSI_S, flags: [.control, .option, .shift, .capsLock])!
        precondition(combo.label == "⌃⌥⇧S")
        precondition(KeyCombo.recorded(code: kVK_ANSI_S, flags: [.shift]) == nil)
        precondition(KeyCombo.recorded(code: kVK_Escape, flags: [.command]) == nil)
        let suite = "notdot.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set([combo.code, combo.modifiers], forKey: "keys")
        precondition(KeyCombo.load("keys", fallback: .clipboard, from: defaults) == combo)
        defaults.set([-1, cmdKey], forKey: "keys")
        precondition(KeyCombo.load("keys", fallback: .clipboard, from: defaults) == .clipboard)

        defaults.set([combo.code, combo.modifiers], forKey: "managerKeys.left")
        let store = ShortcutStore(defaults: defaults) { _ in preconditionFailure() }
        precondition(store.combo(for: .window(.left)) == combo)
        precondition(!store.assign(combo, to: .clipboard))
        precondition(!store.assign(.clipboard, to: .screenshot))
        precondition(!store.assign(.screenshot, to: .window(.right)))
        precondition(store.assign(ShortcutCommand.window(.left).original, to: .window(.left)))
        precondition(store.assign(combo, to: .screenshot))
        precondition(store.assign(combo, to: .screenshot))
        precondition(defaults.array(forKey: "screenshotKeys") as? [Int] == [combo.code, combo.modifiers])
        let restored = ShortcutStore(defaults: defaults) { _ in preconditionFailure() }
        precondition(restored.combo(for: .screenshot) == combo)
        precondition(ShortcutCommand.all.count == 11)
        precondition(restored.combo(for: .window(.center)).label == "⌃⌥Пробел")
        for command in ShortcutCommand.all {
            precondition(restored.assign(command.original, to: command))
            precondition(restored.combo(for: command) == command.original)
        }
        print("OK: shortcut validation, conflicts, saved bindings and reset")
    }
}
