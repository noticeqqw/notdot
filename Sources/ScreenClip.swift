import AppKit

@MainActor
final class ScreenClip {
    private var capture: Process?
    var isCapturing: Bool { capture != nil }

    func takeScreenshot() {
        guard capture == nil else { return }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-i", "-c", "-d"]
        task.terminationHandler = { [weak self] _ in
            Task { @MainActor [weak self] in self?.capture = nil }
        }
        capture = task
        do {
            try task.run()
        } catch {
            capture = nil
            NSAlert(error: error).runModal()
        }
    }

    func stop() {
        if let capture, capture.isRunning { capture.terminate() }
    }
}
