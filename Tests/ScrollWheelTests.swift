import CoreGraphics
import Foundation

@main
struct ScrollWheelTests {
    static func main() {
        let fields: [CGEventField] = [
            .scrollWheelEventDeltaAxis1, .scrollWheelEventDeltaAxis2,
            .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis2,
            .scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2
        ]
        for continuous in [false, true] {
            for (y, x) in [(2, -3), (-1, 0), (0, 4), (0, 0)] {
                let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                                    wheel1: Int32(y), wheel2: Int32(x), wheel3: 0)!
                event.setIntegerValueField(.scrollWheelEventIsContinuous, value: continuous ? 1 : 0)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Double(y) * 1.25)
                event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Double(x) * 1.5)
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: Double(y) * 8)
                event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: Double(x) * 7)
                func values() -> [Double] { fields.map { event.getDoubleValueField($0) } }
                let before = values()
                ScrollWheel.reverse(event)
                precondition(values() == (continuous ? before : before.map { -$0 }), "Deltas: \(before) -> \(values())")
                ScrollWheel.reverse(event)
                precondition(values() == before)
            }
        }
        let other = CGEvent(source: nil)!
        other.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: 3)
        let before = other.getIntegerValueField(.scrollWheelEventDeltaAxis1)
        ScrollWheel.reverse(other)
        precondition(other.getIntegerValueField(.scrollWheelEventDeltaAxis1) == before)
        settingsAndEvents()
        motion()
        print("OK: wheel settings, axes, smooth motion at 60/120 Hz, reversals, modifiers and synthetic events")
    }

    static func settingsAndEvents() {
        let suite = "notdot.tests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let initial = WheelSettings(defaults: defaults)
        precondition(initial.reverse && !initial.smooth && initial.step == 1 && initial.response == .balanced)
        defaults.set(false, forKey: "reverseWheel")
        defaults.set(500, forKey: "wheelStep")
        defaults.set("other", forKey: "wheelResponse")
        var settings = WheelSettings(defaults: defaults)
        precondition(!settings.active && settings.step == 1 && settings.response == .balanced)
        let event = CGEvent(scrollWheelEvent2Source: nil, units: .line, wheelCount: 2,
                            wheel1: -3, wheel2: 2, wheel3: 0)!
        event.flags = []
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: -30)
        event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: 20)
        for reverse in [true, false] {
            for smooth in [true, false] {
                let old = settings
                settings.reverse = reverse
                settings.smooth = smooth
                settings.step = 1.5
                settings.response = .soft
                settings.save(changesFrom: old, to: defaults)
                precondition(WheelSettings(defaults: defaults) == settings)
                precondition(settings.active == (reverse || smooth))
                let expected = reverse ? CGPoint(x: -30, y: 45) : CGPoint(x: 30, y: -45)
                precondition(ScrollWheel.distance(event, settings: settings) == (smooth ? expected : nil))
            }
        }
        settings.smooth = true
        for flag in [CGEventFlags.maskControl, .maskCommand, .maskAlternate] {
            event.flags = flag
            precondition(ScrollWheel.distance(event, settings: settings) == nil)
        }
        event.flags = .maskShift
        precondition(ScrollWheel.distance(event, settings: settings) != nil)
        for field in [CGEventField.scrollWheelEventIsContinuous, .scrollWheelEventScrollPhase,
                      .scrollWheelEventMomentumPhase, .eventSourceUserData] {
            event.setIntegerValueField(field, value: field == .eventSourceUserData ? ScrollWheel.marker : 1)
            precondition(ScrollWheel.distance(event, settings: settings) == nil)
            event.setIntegerValueField(field, value: 0)
        }
        let point = CGPoint(x: 123, y: 456)
        let pixel = ScrollWheel.event(WheelPixels(x: -2, y: 7), source: nil, location: point, flags: .maskShift)!
        precondition(pixel.location == point && pixel.flags.contains(.maskShift))
        precondition(!ScrollWheel.isDiscrete(pixel))
        precondition(pixel.getIntegerValueField(.eventSourceUserData) == ScrollWheel.marker)
        precondition(pixel.getIntegerValueField(.scrollWheelEventPointDeltaAxis1) == 7)
        precondition(pixel.getIntegerValueField(.scrollWheelEventPointDeltaAxis2) == -2)
    }

    static func motion() {
        for response in WheelResponse.allCases {
            for fps in [60.0, 120.0] {
                var motion = WheelMotion()
                motion.add(CGPoint(x: -19, y: 83), at: 0, response: response)
                let first = motion.take(at: 0)
                precondition(first.x < 0 && first.y > 0 && first.y < 83)
                var x = first.x, y = first.y
                for frame in 1...40 {
                    let delta = motion.take(at: Double(frame) / fps)
                    precondition(delta.x <= 0 && delta.y >= 0)
                    x += delta.x
                    y += delta.y
                }
                precondition(!motion.moving && x == -19 && y == 83)
                precondition(motion.take(at: 2).isZero)
            }
        }
        var motion = WheelMotion()
        var total: Int32 = 0
        for i in 0..<100 {
            let time = Double(i) / 400
            motion.add(CGPoint(x: 0, y: 2.5), at: time, response: .soft)
            if i % 5 == 0 { total += motion.take(at: time).y }
        }
        precondition(total > 0 && total < 250)
        total += motion.take(at: 0.5).y
        precondition(total == 250 && !motion.moving)

        motion.add(CGPoint(x: 50, y: 100), at: 1, response: .balanced)
        let first = motion.take(at: 1)
        motion.add(CGPoint(x: 0, y: -20), at: 1.01, response: .balanced)
        let turn = motion.take(at: 1.01)
        let end = motion.take(at: 1.2)
        precondition(first.y > 0 && turn.y < 0 && turn.y + end.y == -20)
        precondition(first.x + turn.x + end.x == 50)
        motion.add(CGPoint(x: 0, y: 50), at: 2, response: .soft)
        motion = WheelMotion()
        precondition(!motion.moving && motion.take(at: 3).isZero)
    }
}
