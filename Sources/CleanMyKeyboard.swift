import AppKit
import IOKit.hidsystem

final class CleanMyKeyboard {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?

    var isActive: Bool {
        guard let port else { return false }
        return CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port)
    }

    private static let systemDefined = CGEventType(rawValue: UInt32(NSEvent.EventType.systemDefined.rawValue))!
    static let mask = [CGEventType.keyDown, .keyUp, .flagsChanged, systemDefined]
        .reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }

    // Only the event type matters. Leave non-keyboard system events alone.
    static func blocks(_ type: CGEventType, subtype: @autoclosure () -> Int16?) -> Bool {
        switch type {
        case .keyDown, .keyUp, .flagsChanged: return true
        case systemDefined: return subtype() == Int16(NX_SUBTYPE_AUX_CONTROL_BUTTONS)
        default: return false
        }
    }

    func start() -> Bool {
        if isActive { return true }
        stop()
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: Self.mask,
            callback: { _, type, event, _ in
                let block = CleanMyKeyboard.blocks(type, subtype: NSEvent(cgEvent: event)?.subtype.rawValue)
                return block ? nil : Unmanaged.passUnretained(event)
            },
            userInfo: nil
        ) else { return false }

        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        guard isActive else {
            stop()
            return false
        }
        return true
    }

    func stop() {
        if let port { CFMachPortInvalidate(port) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        port = nil
        source = nil
    }

    deinit { stop() }
}
