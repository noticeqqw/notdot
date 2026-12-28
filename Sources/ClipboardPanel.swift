import SwiftUI
import Carbon.HIToolbox

@MainActor
final class ClipboardPanel: NSPanel {
    private let history: ClipboardHistory
    private var target: NSRunningApplication?
    private var pendingPaste: DispatchWorkItem?
    private let requestAccess: () -> Void
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    init(history: ClipboardHistory, requestAccess: @escaping () -> Void) {
        self.history = history
        self.requestAccess = requestAccess
        super.init(contentRect: NSRect(x: 0, y: 0, width: 390, height: 402),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        level = .floating
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient]
        isMovableByWindowBackground = true
        sharingType = .none
    }

    func toggle() {
        pendingPaste?.cancel()
        if isVisible { dismiss(); return }
        history.captureChange()
        history.query = ""
        target = NSWorkspace.shared.frontmostApplication
        let autoPaste = AXIsProcessTrusted() && target != nil && target?.processIdentifier != getpid()
        if !autoPaste { target = nil }
        let view = ClipboardView(history: history, autoPaste: autoPaste,
                                 choose: { [weak self] in self?.choose($0) },
                                 close: { [weak self] in self?.dismiss() },
                                 enablePaste: { [weak self] in
                                     self?.dismiss()
                                     self?.requestAccess()
                                 })
        contentView = NSHostingView(rootView: view)
        let point = NSEvent.mouseLocation
        if let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) ?? NSScreen.main {
            let bounds = screen.visibleFrame.insetBy(dx: 10, dy: 10)
            let x = min(max(point.x - frame.width / 2, bounds.minX), bounds.maxX - frame.width)
            let y = min(max(point.y - frame.height - 12, bounds.minY), bounds.maxY - frame.height)
            setFrameOrigin(NSPoint(x: x, y: y))
        }
        makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        pendingPaste?.cancel()
        pendingPaste = nil
        guard contentView != nil else { return }
        contentView = nil
        orderOut(nil)
        target = nil
        history.query = ""
    }

    override func resignKey() {
        super.resignKey()
        if isVisible { dismiss() }
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown {
            switch Int(event.keyCode) {
            case kVK_Escape: dismiss(); return
            case kVK_UpArrow: history.move(-1); return
            case kVK_DownArrow: history.move(1); return
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if let entry = history.selection { choose(entry) }
                return
            default: break
            }
        }
        super.sendEvent(event)
    }

    private func choose(_ entry: ClipboardEntry) {
        guard history.copy(entry) else { NSSound.beep(); return }
        let destination = target
        let change = history.changeToken
        dismiss()
        // The nonactivating panel gives focus back to the original app on dismissal.
        guard let destination, let change else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, !self.isVisible, !destination.isTerminated,
                  NSWorkspace.shared.frontmostApplication?.processIdentifier == destination.processIdentifier,
                  self.history.stillOwns(change), AXIsProcessTrusted(),
                  let source = CGEventSource(stateID: .privateState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            else { return }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.postToPid(destination.processIdentifier)
            up.postToPid(destination.processIdentifier)
        }
        pendingPaste = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }
}
