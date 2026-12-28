import AppKit
import Carbon.HIToolbox

struct KeyCombo: Equatable {
    static let screenshot = KeyCombo(code: kVK_ANSI_4, modifiers: shiftKey | cmdKey)
    static let clipboard = KeyCombo(code: kVK_ANSI_V, modifiers: shiftKey | cmdKey)

    // Physical ANSI keys keep the same labels when switching keyboard layouts.
    private static let labels: [Int: String] = [
        0:"A", 1:"S", 2:"D", 3:"F", 4:"H", 5:"G", 6:"Z", 7:"X", 8:"C", 9:"V",
        11:"B", 12:"Q", 13:"W", 14:"E", 15:"R", 16:"Y", 17:"T", 18:"1", 19:"2",
        20:"3", 21:"4", 22:"6", 23:"5", 24:"=", 25:"9", 26:"7", 27:"−", 28:"8",
        29:"0", 30:"]", 31:"O", 32:"U", 33:"[", 34:"I", 35:"P", 37:"L", 38:"J",
        39:"'", 40:"K", 41:";", 42:"\\", 43:",", 44:"/", 45:"N", 46:"M", 47:".",
        49:"Пробел", 50:"`", 123:"←", 124:"→", 125:"↓", 126:"↑",
        122:"F1", 120:"F2", 99:"F3", 118:"F4", 96:"F5", 97:"F6", 98:"F7",
        100:"F8", 101:"F9", 109:"F10", 103:"F11", 111:"F12"
    ]
    private static let flags: [(NSEvent.ModifierFlags, Int, String)] = [
        (.control, controlKey, "⌃"), (.option, optionKey, "⌥"),
        (.shift, shiftKey, "⇧"), (.command, cmdKey, "⌘")
    ]

    let code: Int
    let modifiers: Int
    var label: String {
        Self.flags.filter { modifiers & $0.1 != 0 }.map { $0.2 }.joined() + (Self.labels[code] ?? "?")
    }

    static func recorded(code: Int, flags: NSEvent.ModifierFlags) -> KeyCombo? {
        let modifiers = self.flags.filter { flags.contains($0.0) }.reduce(0) { $0 | $1.1 }
        return validated(code: code, modifiers: modifiers)
    }

    static func validated(code: Int, modifiers: Int) -> KeyCombo? {
        guard labels[code] != nil, modifiers & (cmdKey | controlKey | optionKey) != 0,
              modifiers & ~(cmdKey | controlKey | optionKey | shiftKey) == 0 else { return nil }
        return KeyCombo(code: code, modifiers: modifiers)
    }

    static func load(_ key: String, fallback: KeyCombo, from defaults: UserDefaults = .standard) -> KeyCombo {
        guard let pair = defaults.array(forKey: key) as? [Int], pair.count == 2 else { return fallback }
        return validated(code: pair[0], modifiers: pair[1]) ?? fallback
    }
}

@MainActor
final class GlobalShortcut {
    // All shortcuts share one application-level Carbon handler.
    private static let signature: OSType = 0x4E544C53 // NTLS
    private static var handler: EventHandlerRef?
    private static var actions: [UInt32: () -> Void] = [:]
    static var onRecordedHotKey: ((KeyCombo) -> Void)?
    let combo: KeyCombo
    // Carbon virtual key codes and the standard modifier flags each fit in 16 bits.
    private var id: UInt32 { (UInt32(combo.modifiers) << 16) | UInt32(combo.code) }
    private let action: () -> Void
    private var hotKey: EventHotKeyRef?
    var isRegistered: Bool { hotKey != nil }

    init(_ combo: KeyCombo, action: @escaping () -> Void) {
        self.combo = combo
        self.action = action
    }

    func replacing(with combo: KeyCombo, enabled: Bool) -> GlobalShortcut? {
        let next = GlobalShortcut(combo, action: action)
        guard !enabled || next.register() else { return nil }
        unregister()
        return next
    }

    private static func installHandler() -> OSStatus {
        guard handler == nil else { return noErr }
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        return InstallEventHandler(GetApplicationEventTarget(), { _, event, _ in
            guard let event else { return OSStatus(eventNotHandledErr) }
            var key = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                                           EventParamType(typeEventHotKeyID), nil,
                                           MemoryLayout<EventHotKeyID>.size, nil, &key)
            guard status == noErr else { return OSStatus(eventNotHandledErr) }
            return MainActor.assumeIsolated {
                guard key.signature == GlobalShortcut.signature, let action = GlobalShortcut.actions[key.id]
                else { return OSStatus(eventNotHandledErr) }
                if let record = GlobalShortcut.onRecordedHotKey {
                    record(KeyCombo(code: Int(key.id & 0xffff), modifiers: Int(key.id >> 16)))
                } else {
                    action()
                }
                return noErr
            }
        }, 1, &type, nil, &handler)
    }

    func register() -> Bool {
        guard hotKey == nil else { return true }
        guard Self.installHandler() == noErr else { return false }
        let result = RegisterEventHotKey(UInt32(combo.code), UInt32(combo.modifiers),
                                         EventHotKeyID(signature: Self.signature, id: id),
                                         GetApplicationEventTarget(), OptionBits(kEventHotKeyExclusive), &hotKey)
        if result == noErr {
            Self.actions[id] = action
        } else {
            unregister()
        }
        return result == noErr
    }

    func unregister() {
        if let hotKey {
            UnregisterEventHotKey(hotKey)
            Self.actions[id] = nil
            self.hotKey = nil
        }
        if Self.actions.isEmpty, let handler = Self.handler {
            RemoveEventHandler(handler)
            Self.handler = nil
        }
    }
}
