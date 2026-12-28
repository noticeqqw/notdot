import Foundation

@main
struct PointerSpeedTests {
    private final class Mock {
        var current = 65536
        var writes = 0
        var writable = true

        func device(_ id: UInt64) -> PointerDevice {
            PointerDevice(id: id, read: { self.current }, write: { value in
                guard self.writable else { return false }
                self.current = value
                self.writes += 1
                return true
            })
        }
    }

    static func main() {
        func eligible(page: Int = 1, usage: Int = 2, builtIn: Bool = false,
                      trackpad: Bool = false, acceleration: String = "HIDMouseAcceleration") -> Bool {
            PointerDevice.eligible(page: page, usage: usage, builtIn: builtIn, trackpad: trackpad,
                                   acceleration: acceleration)
        }
        precondition(eligible())
        precondition(!eligible(usage: 128) && !eligible(builtIn: true))
        precondition(!eligible(page: 13, usage: 12) && !eligible(trackpad: true))
        precondition(!eligible(acceleration: "HIDTrackpadAcceleration"))
        var state = PointerOverrides()
        let mouse = Mock(), second = Mock()
        let first = mouse.device(1), other = second.device(2)
        second.current = 32768
        precondition(state.apply(1, to: [first]) && mouse.writes == 0)
        precondition(state.apply(1.5, to: [first]) && mouse.current == 98304)
        precondition(state.apply(1.5, to: [first]) && mouse.writes == 1)
        precondition(state.apply(0.5, to: [first, other]))
        precondition(mouse.current == 32768 && second.current == 16384)
        precondition(state.hasChanges)
        mouse.current = 70000
        precondition(!state.apply(1, to: [first, other]))
        precondition(mouse.current == 70000 && second.current == 32768 && !state.hasChanges)
        precondition(!state.apply(2, to: [first]) && mouse.current == 70000)
        mouse.writable = false
        precondition(!state.apply(1.5, to: [first]) && !state.hasChanges)
        precondition(state.apply(0.5, to: [other]))
        precondition(!state.apply(1, to: []) && !state.hasChanges)
        second.current = 60000
        precondition(state.apply(1.2, to: [other]) && second.current == 72000)
        precondition(state.apply(1, to: [other]) && second.current == 60000)
        print("OK: external mouse filtering, speed changes, device reconnect, reset, external changes and errors")
    }
}
