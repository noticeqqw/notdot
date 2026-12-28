import CoreGraphics
import Foundation

enum ScrollWheel {
    static func reverse(_ event: CGEvent) {
        guard event.type == .scrollWheel,
              event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 else {
            return
        }

        // Writing a line delta can recalculate the other units. Read all six first.
        let y = event.getDoubleValueField(.scrollWheelEventDeltaAxis1)
        let x = event.getDoubleValueField(.scrollWheelEventDeltaAxis2)
        let fixedY = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1)
        let fixedX = event.getDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2)
        let pixelsY = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let pixelsX = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        event.setDoubleValueField(.scrollWheelEventDeltaAxis1, value: -y)
        event.setDoubleValueField(.scrollWheelEventDeltaAxis2, value: -x)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis1, value: -fixedY)
        event.setDoubleValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -fixedX)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis1, value: -pixelsY)
        event.setDoubleValueField(.scrollWheelEventPointDeltaAxis2, value: -pixelsX)
    }
}

enum WheelResponse: String, CaseIterable {
    case fast, balanced, soft

    var duration: TimeInterval {
        switch self {
        case .fast: return 0.090
        case .balanced: return 0.150
        case .soft: return 0.220
        }
    }
}

struct WheelSettings: Equatable {
    var reverse: Bool
    var smooth: Bool
    var response: WheelResponse
    var step: Double
    var active: Bool { reverse || smooth }

    init(defaults: UserDefaults) {
        reverse = defaults.object(forKey: "reverseWheel") as? Bool ?? true
        smooth = defaults.bool(forKey: "smoothWheel")
        response = WheelResponse(rawValue: defaults.string(forKey: "wheelResponse") ?? "") ?? .balanced
        let saved = defaults.double(forKey: "wheelStep")
        step = (0.5...2).contains(saved) ? saved : 1
    }

    func save(changesFrom old: Self, to defaults: UserDefaults) {
        if reverse != old.reverse { defaults.set(reverse, forKey: "reverseWheel") }
        if smooth != old.smooth { defaults.set(smooth, forKey: "smoothWheel") }
        if response != old.response { defaults.set(response.rawValue, forKey: "wheelResponse") }
        if step != old.step { defaults.set(step, forKey: "wheelStep") }
    }
}

struct WheelPixels: Equatable {
    let x: Int32
    let y: Int32
    var isZero: Bool { x == 0 && y == 0 }
}

// Integrate each axis independently. New ticks extend the remaining travel,
// not the duration of a queue of animations. Keep subpixel rounding error.
struct WheelMotion {
    private struct Axis {
        var remaining = 0.0
        var ready = 0.0
        var last = 0.0
        var end = 0.0

        mutating func advance(to time: TimeInterval) {
            guard time > last, remaining != 0 else { return }
            let left = max(0, end - time) / (end - last)
            let next = remaining * left * left * left
            ready += remaining - next
            remaining = next
            last = time
        }

        mutating func add(_ delta: Double, at time: TimeInterval, duration: TimeInterval) {
            guard delta != 0 else { return }
            if remaining * delta < 0 {
                remaining = 0
                ready = 0
            }
            advance(to: time)
            let starting = remaining == 0
            remaining += delta
            end = time + duration
            last = time
            if starting {
                // Return the first pixels in the original tap callback.
                last -= 1.0 / 120
                advance(to: time)
            }
        }

        mutating func take(at time: TimeInterval) -> Int32 {
            advance(to: time)
            let pixels = Int32(clamping: Int64(ready.rounded()))
            ready -= Double(pixels)
            return pixels
        }
    }

    private var x = Axis()
    private var y = Axis()
    var moving: Bool { x.remaining != 0 || y.remaining != 0 }

    mutating func add(_ distance: CGPoint, at time: TimeInterval, response: WheelResponse) {
        x.add(distance.x, at: time, duration: response.duration)
        y.add(distance.y, at: time, duration: response.duration)
    }

    mutating func take(at time: TimeInterval) -> WheelPixels {
        WheelPixels(x: x.take(at: time), y: y.take(at: time))
    }
}

extension ScrollWheel {
    static let marker: Int64 = 0x6E6F74646F745357 // notdotSW
    static let modifiers: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate, .maskShift]

    static func isDiscrete(_ event: CGEvent) -> Bool {
        event.type == .scrollWheel &&
        event.getIntegerValueField(.scrollWheelEventIsContinuous) == 0 &&
        event.getIntegerValueField(.scrollWheelEventScrollPhase) == 0 &&
        event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
    }

    static func distance(_ event: CGEvent, settings: WheelSettings) -> CGPoint? {
        guard settings.smooth, isDiscrete(event),
              event.getIntegerValueField(.eventSourceUserData) != marker,
              event.flags.intersection([.maskCommand, .maskControl, .maskAlternate]).isEmpty else {
            return nil
        }
        let scale = settings.reverse ? -settings.step : settings.step
        func points(_ pixel: CGEventField, _ fixed: CGEventField, _ line: CGEventField) -> Double {
            let pixels = event.getDoubleValueField(pixel)
            let fraction = event.getDoubleValueField(fixed)
            let units = fraction != 0 ? fraction : event.getDoubleValueField(line)
            return (pixels != 0 ? pixels : 10 * units) * scale
        }
        let x = points(.scrollWheelEventPointDeltaAxis2, .scrollWheelEventFixedPtDeltaAxis2, .scrollWheelEventDeltaAxis2)
        let y = points(.scrollWheelEventPointDeltaAxis1, .scrollWheelEventFixedPtDeltaAxis1, .scrollWheelEventDeltaAxis1)
        guard (x != 0 || y != 0), abs(x) <= 32768, abs(y) <= 32768 else { return nil }
        return CGPoint(x: x, y: y)
    }

    static func event(_ pixels: WheelPixels, source: CGEventSource?, location: CGPoint, flags: CGEventFlags) -> CGEvent? {
        guard let event = CGEvent(scrollWheelEvent2Source: source, units: .pixel, wheelCount: 2,
                                  wheel1: pixels.y, wheel2: pixels.x, wheel3: 0) else { return nil }
        event.location = location
        event.flags = flags
        event.setIntegerValueField(.eventSourceUserData, value: marker)
        return event
    }
}
