import AppKit
import ApplicationServices
import Carbon.HIToolbox

enum WindowPlacement: String, CaseIterable {
    case left, right, top, bottom, topLeft, topRight, bottomLeft, bottomRight, center

    static let modifiers = controlKey | optionKey

    var defaultsKey: String { "managerKeys." + rawValue }

    var key: (code: Int, label: String) {
        switch self {
        case .left:        return (kVK_LeftArrow, "Левая половина")
        case .right:       return (kVK_RightArrow, "Правая половина")
        case .top:         return (kVK_UpArrow, "Верхняя половина")
        case .bottom:      return (kVK_DownArrow, "Нижняя половина")
        case .topLeft:     return (kVK_ANSI_U, "Слева вверху")
        case .topRight:    return (kVK_ANSI_I, "Справа вверху")
        case .bottomLeft:  return (kVK_ANSI_J, "Слева внизу")
        case .bottomRight: return (kVK_ANSI_K, "Справа внизу")
        case .center:      return (kVK_Space, "По центру")
        }
    }

    // Accessibility coordinates start at the top left of the primary display.
    struct Display {
        let frame: CGRect
        let visible: CGRect

        init(frame: CGRect, visible: CGRect, primaryHeight: CGFloat) {
            func convert(_ rect: CGRect) -> CGRect {
                CGRect(x: rect.minX, y: primaryHeight - rect.maxY, width: rect.width, height: rect.height)
            }
            self.frame = convert(frame)
            self.visible = convert(visible)
        }

        static func bestMatch(for window: CGRect, in displays: [Display]) -> Display? {
            func overlap(_ display: Display) -> CGFloat {
                let area = display.frame.intersection(window)
                return area.width * area.height
            }
            return displays.max { overlap($0) < overlap($1) }
        }
    }

    // Split odd lengths without a gap. If an app enforces its own size, keep
    // the requested outer edges aligned and the title bar on screen.
    func target(in area: CGRect, actualSize: CGSize? = nil) -> CGRect {
        if self == .center {
            let size = actualSize ?? area.insetBy(dx: (area.width * 0.1).rounded(),
                                                  dy: (area.height * 0.1).rounded()).size
            return CGRect(x: area.minX + max(0, floor((area.width - size.width) / 2)),
                          y: area.minY + max(0, floor((area.height - size.height) / 2)),
                          width: size.width, height: size.height)
        }
        let right = self == .right || self == .topRight || self == .bottomRight
        let bottom = self == .bottom || self == .bottomLeft || self == .bottomRight
        var size = area.size
        if self != .top && self != .bottom {
            size.width = (area.width / 2).rounded(right ? .up : .down)
        }
        if self != .left && self != .right {
            size.height = (area.height / 2).rounded(bottom ? .up : .down)
        }
        if let actualSize { size = actualSize }
        var point = area.origin
        if right { point.x = max(area.minX, area.maxX - size.width) }
        if bottom { point.y = max(area.minY, area.maxY - size.height) }
        return CGRect(origin: point, size: size)
    }

    func place(_ window: ManagedWindow, on displays: [Display], isCurrent: () -> Bool) {
        guard isCurrent(), window.canMove, var frame = window.frame,
              let area = Display.bestMatch(for: frame, in: displays)?.visible else { return }
        let goal = target(in: area)
        guard frame != goal else { return }

        // Make room before growing. An app can clamp the requested size to
        // the space remaining to the right and below the window's origin.
        var resizable = frame.size != goal.size && window.canResize
        var start = frame.origin
        if resizable && frame.width < goal.width && frame.minX + goal.width > area.maxX { start.x = goal.minX }
        if resizable && frame.height < goal.height && frame.minY + goal.height > area.maxY { start.y = goal.minY }
        if start != frame.origin {
            guard isCurrent(), window.move(to: start), let moved = window.frame else { return }
            frame = moved
        }

        // Read back both attributes after each write. Allow one correction if
        // the app changed the size during a move or limited growth initially.
        for _ in 0..<2 {
            let previous = frame
            if resizable && frame.size != goal.size {
                guard isCurrent() else { return }
                resizable = window.resize(to: goal.size)
                guard let resized = window.frame else { return }
                frame = resized
            }
            let aligned = target(in: area, actualSize: frame.size)
            if frame.origin != aligned.origin {
                guard isCurrent(), window.move(to: aligned.origin), let moved = window.frame else { return }
                frame = moved
            }
            if frame == goal || frame == previous { return }
            if frame == aligned && frame.width >= goal.width && frame.height >= goal.height { return }
        }
    }
}

protocol ManagedWindow: Sendable {
    var isFocused: Bool { get }
    var canMove: Bool { get }
    var canResize: Bool { get }
    var frame: CGRect? { get }
    func move(to point: CGPoint) -> Bool
    func resize(to size: CGSize) -> Bool
}

@MainActor
final class WindowManager {
    private let queue: OperationQueue
    private let hasAccess: @Sendable () -> Bool

    init(queue: OperationQueue = OperationQueue(), hasAccess: @escaping @Sendable () -> Bool = { AXIsProcessTrusted() }) {
        self.queue = queue
        self.hasAccess = hasAccess
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
    }

    func cancel() {
        queue.cancelAllOperations()
    }

    func move(_ placement: WindowPlacement) {
        let screens = NSScreen.screens
        guard let primary = screens.first, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != getpid() else { return }
        let displays = screens.map {
            WindowPlacement.Display(frame: $0.frame, visible: $0.visibleFrame, primaryHeight: primary.frame.height)
        }
        move(placement, on: displays) { AccessibilityWindow(pid: app.processIdentifier) }
    }

    func move(_ placement: WindowPlacement, on displays: [WindowPlacement.Display], focusedWindow: () -> ManagedWindow?) {
        cancel()
        // Resolve the window at key-down. A delayed operation must never
        // redirect the shortcut to a different window of the same process.
        guard hasAccess(), let window = focusedWindow() else { return }
        let operation = BlockOperation()
        operation.addExecutionBlock { [weak operation, hasAccess] in
            guard let operation, !operation.isCancelled else { return }
            placement.place(window, on: displays) {
                // A focus query can block while another shortcut cancels us.
                guard !operation.isCancelled, hasAccess(), window.isFocused else { return false }
                return !operation.isCancelled
            }
        }
        queue.addOperation(operation)
    }
}

// Immutable AX handles are captured on the main thread and used by one serial worker.
private struct AccessibilityWindow: ManagedWindow, @unchecked Sendable {
    let application: AXUIElement
    let window: AXUIElement

    init?(pid: pid_t) {
        let app = AXUIElementCreateApplication(pid)
        // Bound the sole synchronous AX query on the hot-key path.
        AXUIElementSetMessagingTimeout(app, 0.05)
        guard let focused = Self.attribute(app, kAXFocusedWindowAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        application = app
        window = focused as! AXUIElement
        AXUIElementSetMessagingTimeout(application, 0.3)
        AXUIElementSetMessagingTimeout(window, 0.3)
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
        return result
    }

    private func value(_ name: String) -> AXValue? {
        guard let item = Self.attribute(window, name), CFGetTypeID(item) == AXValueGetTypeID() else { return nil }
        return (item as! AXValue)
    }

    private func settable(_ name: String) -> Bool {
        var allowed = DarwinBoolean(false)
        return AXUIElementIsAttributeSettable(window, name as CFString, &allowed) == .success && allowed.boolValue
    }

    var isFocused: Bool {
        guard Self.attribute(application, kAXFrontmostAttribute) as? Bool == true,
              let current = Self.attribute(application, kAXFocusedWindowAttribute) else { return false }
        return CFEqual(current, window)
    }

    var canMove: Bool {
        Self.attribute(window, "AXFullScreen") as? Bool != true &&
            Self.attribute(window, kAXMinimizedAttribute) as? Bool != true && settable(kAXPositionAttribute)
    }

    var canResize: Bool { settable(kAXSizeAttribute) }

    var frame: CGRect? {
        var point = CGPoint.zero
        var size = CGSize.zero
        guard let location = value(kAXPositionAttribute), let dimensions = value(kAXSizeAttribute),
              AXValueGetValue(location, .cgPoint, &point), AXValueGetValue(dimensions, .cgSize, &size)
        else { return nil }
        return CGRect(origin: point, size: size)
    }

    func move(to point: CGPoint) -> Bool {
        var point = point
        guard let value = AXValueCreate(.cgPoint, &point) else { return false }
        return AXUIElementSetAttributeValue(window, kAXPositionAttribute as CFString, value) == .success
    }

    func resize(to size: CGSize) -> Bool {
        var size = size
        guard let value = AXValueCreate(.cgSize, &size) else { return false }
        return AXUIElementSetAttributeValue(window, kAXSizeAttribute as CFString, value) == .success
    }
}
