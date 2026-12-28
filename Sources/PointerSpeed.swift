import Combine
import Foundation
import IOKit.hid
import IOKit.hidsystem

struct PointerDevice {
    let id: UInt64
    let read: () -> Int?
    let write: (Int) -> Bool

    // A keyboard or built-in trackpad can also conform to the mouse usage.
    static func eligible(page: Int?, usage: Int?, builtIn: Bool, trackpad: Bool, acceleration: String?) -> Bool {
        page == 1 && usage == 2 && !builtIn && !trackpad && acceleration == kIOHIDMouseAccelerationTypeKey
    }

    static func connected() -> [PointerDevice] {
        let client = IOHIDEventSystemClientCreateSimpleClient(nil)
        let services = IOHIDEventSystemClientCopyServices(client) as? [IOHIDServiceClient] ?? []
        return services.compactMap { service in
            guard IOHIDServiceClientConformsTo(service, 1, 2) != 0 else { return nil }
            func property(_ key: String) -> AnyObject? {
                IOHIDServiceClientCopyProperty(service, key as CFString)
            }
            guard eligible(page: property(kIOHIDPrimaryUsagePageKey) as? Int,
                           usage: property(kIOHIDPrimaryUsageKey) as? Int,
                           builtIn: (property(kIOHIDBuiltInKey) as? NSNumber)?.boolValue == true,
                           trackpad: IOHIDServiceClientConformsTo(service, 13, 5) != 0,
                           acceleration: property(kIOHIDPointerAccelerationTypeKey) as? String),
                  let id = IOHIDServiceClientGetRegistryID(service) as? NSNumber else { return nil }
            // Use this service's tracking setting. Never change global preferences or hardware DPI.
            let key = kIOHIDMouseAccelerationTypeKey
            return PointerDevice(id: id.uint64Value, read: { [client] in
                withExtendedLifetime(client) { property(key) as? Int }
            }, write: { value in
                IOHIDServiceClientSetProperty(service, key as CFString, NSNumber(value: value))
            })
        }
    }
}

struct PointerOverrides {
    private struct Change {
        let baseline: Int
        let applied: Int
    }
    private var changes: [UInt64: Change] = [:]
    var hasChanges: Bool { !changes.isEmpty }

    // An external change takes precedence, including during reset and termination.
    mutating func apply(_ factor: Double, to devices: [PointerDevice]) -> Bool {
        let connected = Set(devices.map(\.id))
        changes = changes.filter { connected.contains($0.key) }
        var success = !devices.isEmpty
        for device in devices {
            guard let current = device.read() else { success = false; continue }
            if let change = changes[device.id], change.applied != current {
                changes[device.id] = nil
                success = false
                continue
            }
            let baseline = changes[device.id]?.baseline ?? current
            guard baseline > 0, baseline <= Int(Int32.max), (0.5...1.5).contains(factor) else {
                success = false
                continue
            }
            let desired = Int((Double(baseline) * factor).rounded())
            guard desired > 0, desired <= Int(Int32.max) else { success = false; continue }
            if current != desired {
                guard device.write(desired) else { success = false; continue }
                changes[device.id] = Change(baseline: baseline, applied: desired)
                guard device.read() == desired else { success = false; continue }
            }
            if factor == 1 { changes[device.id] = nil }
        }
        return success
    }
}

@MainActor
final class PointerSpeed: ObservableObject {
    @Published private(set) var factor: Double
    @Published private(set) var available = false
    private var overrides = PointerOverrides()
    private var devices: [PointerDevice] = []
    private var monitor: MouseMonitor?
    private var pendingRefresh: DispatchWorkItem?
    private var visible = false
    private var suspended = false
    private let defaults: UserDefaults
    private static let key = "mouseTrackingFactor"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let saved = defaults.double(forKey: Self.key)
        factor = (0.5...1.5).contains(saved) ? saved : 1
    }

    func setVisible(_ visible: Bool) {
        self.visible = visible
        if visible { refresh() }
        else if factor == 1 && !overrides.hasChanges { stopMonitoring() }
    }

    func set(_ value: Double) {
        guard !suspended, (0.5...1.5).contains(value), value != factor else { return }
        factor = value
        apply()
    }

    private func apply() {
        let success = overrides.apply(factor, to: devices)
        if !success && !devices.isEmpty && factor != 1 {
            _ = overrides.apply(1, to: devices)
            factor = 1
        }
        if available != success { available = success }
        let saved = defaults.object(forKey: Self.key) as? Double
        if factor == 1 {
            if saved != nil { defaults.removeObject(forKey: Self.key) }
        } else if saved != factor {
            defaults.set(factor, forKey: Self.key)
        }
    }

    func refresh() {
        guard !suspended else { return }
        if visible || factor != 1 || overrides.hasChanges {
            if monitor == nil {
                monitor = MouseMonitor { [weak self] in self?.deviceChanged() }
            }
            devices = PointerDevice.connected()
            apply()
        } else {
            stopMonitoring()
        }
    }

    private func deviceChanged() {
        // USB receivers publish several interfaces before the pointer service is ready.
        pendingRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: work)
    }

    private func stopMonitoring() {
        pendingRefresh?.cancel()
        pendingRefresh = nil
        monitor = nil
        devices = []
    }

    func suspend() {
        suspended = true
        if overrides.hasChanges { _ = overrides.apply(1, to: devices) }
        stopMonitoring()
    }

    func resume() {
        suspended = false
        refresh()
    }
}

// Observe registry changes only. Do not open devices or listen to their input reports.
private final class MouseMonitor {
    private let port: IONotificationPortRef
    private var added: io_iterator_t = 0
    private var removed: io_iterator_t = 0
    private let changed: @MainActor () -> Void

    init?(_ changed: @escaping @MainActor () -> Void) {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
        self.port = port
        self.changed = changed
        IONotificationPortSetDispatchQueue(port, .main)
        let callback: IOServiceMatchingCallback = { ref, iterator in
            MouseMonitor.drain(iterator)
            guard let ref else { return }
            let monitor = Unmanaged<MouseMonitor>.fromOpaque(ref).takeUnretainedValue()
            MainActor.assumeIsolated { monitor.changed() }
        }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, IOServiceMatching("IOHIDDevice"),
                                               callback, context, &added) == KERN_SUCCESS,
              IOServiceAddMatchingNotification(port, kIOTerminatedNotification, IOServiceMatching("IOHIDDevice"),
                                               callback, context, &removed) == KERN_SUCCESS else { return nil }
        Self.drain(added)
        Self.drain(removed)
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    deinit {
        if added != 0 { IOObjectRelease(added) }
        if removed != 0 { IOObjectRelease(removed) }
        IONotificationPortDestroy(port)
    }
}
