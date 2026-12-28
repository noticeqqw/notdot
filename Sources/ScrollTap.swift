@preconcurrency import CoreGraphics
import AppKit
import QuartzCore

// The event tap and frame callbacks share the main run loop.
@MainActor
final class ScrollTap {
    private var port: CFMachPort?
    private var source: CFRunLoopSource?
    private var settings: WheelSettings?
    private var motion = WheelMotion()
    private var stopFrames: (() -> Void)?
    private var windowNumber = 0
    private var flags: CGEventFlags = []
    private lazy var pixelSource: CGEventSource? = {
        let source = CGEventSource(stateID: .privateState)
        source?.localEventsSuppressionInterval = 0
        return source
    }()

    func start(_ settings: WheelSettings) -> Bool {
        if self.settings != settings { cancelMotion() }
        self.settings = settings
        if let port, CFMachPortIsValid(port) {
            if !CGEvent.tapIsEnabled(tap: port) { CGEvent.tapEnable(tap: port, enable: true) }
            return CGEvent.tapIsEnabled(tap: port)
        }
        stop()
        let mask = CGEventMask(1) << CGEventType.scrollWheel.rawValue
        guard let port = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: mask,
            callback: { _, type, event, context in
                guard let context else { return Unmanaged.passUnretained(event) }
                return MainActor.assumeIsolated {
                    let tap = Unmanaged<ScrollTap>.fromOpaque(context).takeUnretainedValue()
                    if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                        tap.cancelMotion()
                        if let port = tap.port { CGEvent.tapEnable(tap: port, enable: true) }
                        return Unmanaged.passUnretained(event)
                    }
                    return tap.process(event)
                }
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        ) else { return false }
        guard let source = CFMachPortCreateRunLoopSource(nil, port, 0) else {
            CFMachPortInvalidate(port)
            return false
        }
        self.port = port
        self.source = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        return CGEvent.tapIsEnabled(tap: port)
    }

    private func process(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        let original = Unmanaged.passUnretained(event)
        guard let settings, event.getIntegerValueField(.eventSourceUserData) != ScrollWheel.marker else { return original }
        guard ScrollWheel.isDiscrete(event) else {
            if motion.moving { cancelMotion() }
            return original
        }
        func passThrough() -> Unmanaged<CGEvent> {
            if motion.moving { cancelMotion() }
            if settings.reverse { ScrollWheel.reverse(event) }
            return original
        }
        guard let distance = ScrollWheel.distance(event, settings: settings), let pixelSource else {
            return passThrough()
        }

        let point = NSEvent.mouseLocation
        let target = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if target != windowNumber || flags.intersection(ScrollWheel.modifiers) != event.flags.intersection(ScrollWheel.modifiers) {
            cancelMotion()
        }
        if stopFrames == nil {
            guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return passThrough() }
            startFrames(on: screen)
        }
        windowNumber = target
        flags = event.flags
        let time = CACurrentMediaTime()
        motion.add(distance, at: time, response: settings.response)
        let pixels = motion.take(at: time)
        guard !pixels.isZero else { return nil }
        guard let first = ScrollWheel.event(pixels, source: pixelSource, location: event.location, flags: flags)
        else { return passThrough() }
        return Unmanaged.passRetained(first)
    }

    private func startFrames(on screen: NSScreen) {
        if #available(macOS 14, *) {
            let link = screen.displayLink(target: self, selector: #selector(frame))
            link.add(to: .main, forMode: .common)
            stopFrames = { link.invalidate() }
        } else {
            let rate = min(120, max(60, screen.maximumFramesPerSecond))
            let timer = Timer(timeInterval: 1 / Double(rate), target: self, selector: #selector(frame),
                              userInfo: nil, repeats: true)
            RunLoop.main.add(timer, forMode: .common)
            stopFrames = { timer.invalidate() }
        }
    }

    @objc private func frame() {
        let pixels = motion.take(at: CACurrentMediaTime())
        if !pixels.isZero {
            // The tap-disabled callback and stop() already cancel pending frames.
            // Polling tapIsEnabled here makes a synchronous WindowServer call per frame.
            let current = CGEventSource.flagsState(.combinedSessionState)
            guard flags.intersection(ScrollWheel.modifiers) == current.intersection(ScrollWheel.modifiers),
                  NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0) == windowNumber,
                  let point = CGEvent(source: nil)?.location,
                  let event = ScrollWheel.event(pixels, source: pixelSource, location: point, flags: flags)
            else { cancelMotion(); return }
            event.post(tap: .cgSessionEventTap)
        }
        if !motion.moving {
            stopFrames?()
            stopFrames = nil
        }
    }

    private func cancelMotion() {
        stopFrames?()
        stopFrames = nil
        motion = WheelMotion()
    }

    func stop() {
        cancelMotion()
        if let source {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            self.source = nil
        }
        if let port {
            CFMachPortInvalidate(port)
            self.port = nil
        }
    }
}
