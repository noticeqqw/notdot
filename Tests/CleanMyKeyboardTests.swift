import AppKit
import IOKit.hidsystem

// Verify filtering without installing a tap or posting input to the user's session.
@main
struct CleanMyKeyboardTests {
    static func main() {
        let keyboard = CleanMyKeyboard()
        precondition(!keyboard.isActive)
        keyboard.stop()
        precondition(!keyboard.isActive)

        func subscribed(_ type: CGEventType) -> Bool {
            CleanMyKeyboard.mask & (1 << type.rawValue) != 0
        }

        for type in [CGEventType.keyDown, .keyUp, .flagsChanged] {
            precondition(subscribed(type))
            precondition(CleanMyKeyboard.blocks(type, subtype: nil))
        }
        let system = CGEventType(rawValue: UInt32(NSEvent.EventType.systemDefined.rawValue))!
        precondition(subscribed(system))
        precondition(CleanMyKeyboard.blocks(system, subtype: Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS)))
        precondition(!CleanMyKeyboard.blocks(system, subtype: nil))
        precondition(!CleanMyKeyboard.blocks(system, subtype: 1))

        for type in [CGEventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                     .mouseMoved, .leftMouseDragged, .scrollWheel, .tabletPointer] {
            precondition(!subscribed(type))
            precondition(!CleanMyKeyboard.blocks(type, subtype: nil))
        }
        for type in [CGEventType.tapDisabledByTimeout, .tapDisabledByUserInput] {
            precondition(!CleanMyKeyboard.blocks(type, subtype: nil))
        }
        print("OK: keyboard, modifiers, media keys, pointer and other system events")
    }
}
