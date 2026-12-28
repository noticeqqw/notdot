@preconcurrency import ApplicationServices
import ServiceManagement
import SwiftUI

@main
struct NotdotApp: App {
    @NSApplicationDelegateAdaptor(NoticeSettings.self) private var settings

    private static let dot: NSImage = {
        let image = NSImage(size: NSSize(width: 17, height: 17), flipped: false) { bounds in
            NSColor.black.setFill()
            NSBezierPath(ovalIn: bounds.insetBy(dx: 4, dy: 4)).fill()
            return true
        }
        image.isTemplate = true
        return image
    }()

    var body: some Scene {
        MenuBarExtra {
            ToolsMenu(settings: settings)
                .onAppear { settings.refresh() }
        } label: {
            (settings.cleaningEnabled ? Image(systemName: "keyboard.fill") : Image(nsImage: Self.dot))
                .accessibilityLabel("notdot")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class NoticeSettings: NSObject, NSApplicationDelegate, ObservableObject {
    private let scrollTap = ScrollTap()
    let pointer = PointerSpeed()
    private let clip = ScreenClip()
    private let history = ClipboardHistory()
    private var panel: ClipboardPanel?
    private let windowManager = WindowManager()
    let finder = FinderSettings()
    private(set) lazy var shortcuts = ShortcutStore { [weak self] command in
        guard let self else { return }
        switch command {
        case .screenshot: self.clip.takeScreenshot()
        case .clipboard: self.openHistory()
        case .window(let placement):
            guard self.managerEnabled, self.inactiveReasons.isEmpty else { return }
            guard AXIsProcessTrusted() else {
                self.refreshManager()
                return
            }
            self.windowManager.move(placement)
        }
    }
    private let keyboard = CleanMyKeyboard()
    private var inactiveReasons: Set<Notification.Name> = []
    private let defaults = UserDefaults.standard
    private let screenshotEnabledKey = "screenshotShortcut"
    private let historyEnabledKey = "clipboardHistoryEnabled"
    private let managerKey = "manager_ok"

    @Published private(set) var wheel = WheelSettings(defaults: .standard)
    @Published private(set) var needsAccess = false
    @Published private(set) var screenshotEnabled = false
    @Published private(set) var historyEnabled = false
    @Published private(set) var managerEnabled = false
    @Published private(set) var managerNeedsAccess = false
    @Published private(set) var cleaningEnabled = false
    @Published private(set) var keyboardNeedsAccess = false
    @Published private(set) var loginStatus = SMAppService.Status.notRegistered

    func applicationDidFinishLaunching(_ notification: Notification) {
        defaults.register(defaults: [screenshotEnabledKey: true, historyEnabledKey: true, managerKey: true])
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(sessionInactive), name: name, object: nil)
        }
        for name in [NSWorkspace.didWakeNotification, NSWorkspace.screensDidWakeNotification,
                     NSWorkspace.sessionDidBecomeActiveNotification] {
            NSWorkspace.shared.notificationCenter.addObserver(
                self, selector: #selector(sessionActive), name: name, object: nil)
        }
        if CommandLine.arguments.contains("--enable-login") {
            switch SMAppService.mainApp.status {
            case .enabled: break
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: setLogin(true)
            }
        }
        refresh()
    }

    func applicationWillTerminate(_ notification: Notification) {
        NSWorkspace.shared.notificationCenter.removeObserver(self)
        stopCleaning()
        scrollTap.stop()
        pointer.suspend()
        shortcuts.stop()
        history.stop()
        windowManager.cancel()
        clip.stop()
    }

    func refresh() {
        finder.refresh()
        if keyboardNeedsAccess && AXIsProcessTrusted() { keyboardNeedsAccess = false }
        if cleaningEnabled && !keyboard.isActive { stopCleaning() }
        refreshWheel()
        pointer.refresh()
        refreshScreenshot()
        refreshHistory()
        refreshManager()
        let status = SMAppService.mainApp.status
        if loginStatus != status { loginStatus = status }
    }

    func setWheel<Value>(_ key: WritableKeyPath<WheelSettings, Value>, _ value: Value) {
        var updated = wheel
        updated[keyPath: key] = value
        guard updated != wheel else { return }
        updated.save(changesFrom: wheel, to: defaults)
        wheel = updated
        refreshWheel()
    }

    func requestAccess() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func refreshWheel() {
        let active = wheel.active && inactiveReasons.isEmpty
        let missing = active && !(AXIsProcessTrusted() && scrollTap.start(wheel))
        if !active || missing { scrollTap.stop() }
        if needsAccess != missing { needsAccess = missing }
    }

    func takeScreenshot() {
        NSApp.keyWindow?.orderOut(nil)
        DispatchQueue.main.async { [weak self] in self?.clip.takeScreenshot() }
    }

    func setScreenshot(_ enabled: Bool) {
        defaults.set(enabled, forKey: screenshotEnabledKey)
        refreshScreenshot()
    }

    private func refreshScreenshot() {
        let enabled = defaults.bool(forKey: screenshotEnabledKey)
        shortcuts.setActive(enabled, for: .screenshot)
        if screenshotEnabled != enabled { screenshotEnabled = enabled }
    }

    func setHistory(_ enabled: Bool) {
        defaults.set(enabled, forKey: historyEnabledKey)
        refreshHistory()
    }

    private func refreshHistory() {
        let enabled = defaults.bool(forKey: historyEnabledKey)
        shortcuts.setActive(enabled, for: .clipboard)
        if enabled {
            if inactiveReasons.isEmpty { history.start() }
        } else if historyEnabled {
            panel?.dismiss()
            panel = nil
            history.stop()
        }
        if historyEnabled != enabled { historyEnabled = enabled }
    }

    func setManager(_ enabled: Bool) {
        defaults.set(enabled, forKey: managerKey)
        refreshManager()
    }

    private func setWindowShortcutsActive(_ active: Bool) {
        if !active { windowManager.cancel() }
        for command in ShortcutCommand.windows { shortcuts.setActive(active, for: command) }
    }

    private func refreshManager() {
        let enabled = defaults.bool(forKey: managerKey)
        let missing = enabled && !AXIsProcessTrusted()
        setWindowShortcutsActive(enabled && !missing && inactiveReasons.isEmpty)
        if managerEnabled != enabled { managerEnabled = enabled }
        if managerNeedsAccess != missing { managerNeedsAccess = missing }
    }

    func openHistory() {
        guard historyEnabled, inactiveReasons.isEmpty, NSApp.modalWindow == nil else { return }
        if panel == nil {
            panel = ClipboardPanel(history: history) { [weak self] in self?.requestAccess() }
        }
        guard let panel else { return }
        if let window = NSApp.keyWindow, window !== panel, !panel.isVisible {
            window.orderOut(nil)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.historyEnabled, self.inactiveReasons.isEmpty else { return }
                panel.toggle()
            }
        } else {
            panel.toggle()
        }
    }

    @objc private func sessionInactive(_ notification: Notification) {
        let wasActive = inactiveReasons.isEmpty
        inactiveReasons.insert(notification.name)
        guard wasActive else { return }
        stopCleaning()
        scrollTap.stop()
        pointer.suspend()
        setWindowShortcutsActive(false)
        history.pause()
        panel?.dismiss()
    }

    @objc private func sessionActive(_ notification: Notification) {
        let reason: Notification.Name
        switch notification.name {
        case NSWorkspace.didWakeNotification: reason = NSWorkspace.willSleepNotification
        case NSWorkspace.screensDidWakeNotification: reason = NSWorkspace.screensDidSleepNotification
        default: reason = NSWorkspace.sessionDidResignActiveNotification
        }
        guard inactiveReasons.remove(reason) != nil, inactiveReasons.isEmpty else { return }
        if historyEnabled { history.start() }
        pointer.resume()
        refreshWheel()
        refreshManager()
    }

    func setCleaning(_ enabled: Bool) {
        guard enabled else {
            stopCleaning()
            return
        }
        guard !cleaningEnabled, inactiveReasons.isEmpty else { return }
        guard AXIsProcessTrusted(), keyboard.start() else {
            keyboardNeedsAccess = true
            return
        }
        keyboardNeedsAccess = false
        cleaningEnabled = true
    }

    private func stopCleaning() {
        guard cleaningEnabled else { return }
        keyboard.stop()
        cleaningEnabled = false
    }

    func setLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            NSAlert(error: error).runModal()
        }
        loginStatus = SMAppService.mainApp.status
        if loginStatus == .requiresApproval {
            SMAppService.openSystemSettingsLoginItems()
        }
    }
}
