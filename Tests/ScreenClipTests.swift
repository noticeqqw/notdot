import Foundation

// Only linked in this test executable. No desktop selection or clipboard writes.
final class Process {
    static var launched: [Process] = []
    var executableURL: URL?
    var arguments: [String]?
    var terminationHandler: ((Process) -> Void)?
    var isRunning = false

    func run() throws {
        isRunning = true
        Self.launched.append(self)
    }

    func terminate() {
        isRunning = false
        terminationHandler?(self)
    }
}

@main
struct ScreenClipTests {
    @MainActor
    static func main() {
        let clip = ScreenClip()
        precondition(!clip.isCapturing && Process.launched.isEmpty)
        clip.takeScreenshot()
        clip.takeScreenshot()
        precondition(clip.isCapturing && Process.launched.count == 1)
        let task = Process.launched[0]
        precondition(task.executableURL?.path == "/usr/sbin/screencapture")
        precondition(task.arguments == ["-i", "-c", "-d"])
        task.terminate()
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        precondition(!clip.isCapturing)
        clip.takeScreenshot()
        precondition(Process.launched.count == 2)
        clip.stop()
        precondition(!Process.launched[1].isRunning)
        print("OK: interactive clipboard capture arguments, duplicate guard, cancellation, retry, quit")
    }
}
