import AppKit
import Carbon.HIToolbox

@main
struct WindowPlacementTests {
    @MainActor
    static func main() {
        let primary = WindowPlacement.Display(
            frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
            visible: CGRect(x: 60, y: 0, width: 1380, height: 875),
            primaryHeight: 900)
        let secondary = WindowPlacement.Display(
            frame: CGRect(x: -1200, y: 200, width: 1200, height: 1000),
            visible: CGRect(x: -1200, y: 250, width: 1200, height: 922),
            primaryHeight: 900)
        precondition(primary.visible == CGRect(x: 60, y: 25, width: 1380, height: 875))
        precondition(secondary.visible == CGRect(x: -1200, y: -272, width: 1200, height: 922))
        let window = CGRect(x: -400, y: 60, width: 600, height: 400)
        let match = WindowPlacement.Display.bestMatch(for: window, in: [primary, secondary])
        precondition(match?.frame == secondary.frame)
        precondition(WindowPlacement.bottomRight.target(in: secondary.visible) ==
                     CGRect(x: -600, y: 189, width: 600, height: 461))

        let area = CGRect(x: 12, y: 25, width: 1001, height: 801)
        let expected = [
            kVK_LeftArrow: CGRect(x: 12, y: 25, width: 500, height: 801),
            kVK_RightArrow: CGRect(x: 512, y: 25, width: 501, height: 801),
            kVK_UpArrow: CGRect(x: 12, y: 25, width: 1001, height: 400),
            kVK_DownArrow: CGRect(x: 12, y: 425, width: 1001, height: 401),
            kVK_ANSI_U: CGRect(x: 12, y: 25, width: 500, height: 400),
            kVK_ANSI_I: CGRect(x: 512, y: 25, width: 501, height: 400),
            kVK_ANSI_J: CGRect(x: 12, y: 425, width: 500, height: 401),
            kVK_ANSI_K: CGRect(x: 512, y: 425, width: 501, height: 401),
            kVK_Space: CGRect(x: 112, y: 105, width: 801, height: 641)
        ]
        precondition(WindowPlacement.modifiers == (controlKey | optionKey))
        precondition(Set(WindowPlacement.allCases.map { $0.key.code }) == Set(expected.keys))
        precondition(Set(WindowPlacement.allCases.map(\.defaultsKey)).count == expected.count)
        precondition(Set(WindowPlacement.allCases.map { $0.key.label }).count == expected.count)
        for placement in WindowPlacement.allCases {
            precondition(placement.target(in: area) == expected[placement.key.code])
        }
        let large = CGSize(width: 720, height: 530)
        precondition(WindowPlacement.bottomRight.target(in: area, actualSize: large).origin == CGPoint(x: 293, y: 296))
        let oversized = CGSize(width: 1200, height: 900)
        precondition(WindowPlacement.bottomRight.target(in: area, actualSize: oversized).origin == area.origin)
        testPlacement()
        testPendingCommands()
        print("OK: window manager shortcuts, displays, edge constraints, focus, cancellation, access")
    }
}

// Mutate the fake only on the worker or while its queue is suspended/drained.
private final class TestWindow: ManagedWindow, @unchecked Sendable {
    static let area = CGRect(x: 0, y: 0, width: 1200, height: 800)
    static let display = WindowPlacement.Display(frame: area, visible: area, primaryHeight: area.height)
    var bounds = CGRect(x: 900, y: 500, width: 300, height: 300)
    var frame: CGRect? { bounds }
    var minimum = CGSize.zero
    var isFocused = true
    var canMove = true
    var canResize = true
    var access = true
    var afterMove: (() -> Void)?
    var writes: [String] = []

    func move(to point: CGPoint) -> Bool {
        writes.append("move")
        bounds.origin = point
        afterMove?()
        return true
    }

    func resize(to size: CGSize) -> Bool {
        precondition(canResize)
        writes.append("resize")
        bounds.size = CGSize(
            width: max(minimum.width, min(size.width, Self.area.maxX - bounds.minX)),
            height: max(minimum.height, min(size.height, Self.area.maxY - bounds.minY)))
        return true
    }
}

extension WindowPlacementTests {
    private static func testPlacement() {
        let displays = [TestWindow.display]
        for placement in WindowPlacement.allCases {
            let window = TestWindow()
            placement.place(window, on: displays) { true }
            precondition(window.bounds == placement.target(in: TestWindow.area))
            window.writes.removeAll()
            placement.place(window, on: displays) { true }
            precondition(window.writes.isEmpty)
        }

        let constrained = TestWindow()
        constrained.minimum = CGSize(width: 720, height: 530)
        WindowPlacement.bottomRight.place(constrained, on: displays) { true }
        precondition(constrained.bounds == CGRect(x: 480, y: 270, width: 720, height: 530))

        let fixed = TestWindow()
        fixed.canResize = false
        WindowPlacement.topRight.place(fixed, on: displays) { true }
        precondition(fixed.bounds == CGRect(x: 900, y: 0, width: 300, height: 300))
        precondition(fixed.writes == ["move"])

        WindowPlacement.center.place(fixed, on: displays) { true }
        precondition(fixed.bounds == CGRect(x: 450, y: 250, width: 300, height: 300))

        let blocked = TestWindow()
        blocked.canMove = false
        WindowPlacement.left.place(blocked, on: displays) { true }
        precondition(blocked.writes.isEmpty)
    }

    @MainActor
    private static func testPendingCommands() {
        let queue = OperationQueue()
        let first = TestWindow()
        let second = TestWindow()
        let manager = WindowManager(queue: queue, hasAccess: { first.access })
        let displays = [TestWindow.display]
        func drain() {
            queue.isSuspended = false
            queue.waitUntilAllOperationsAreFinished()
        }

        queue.isSuspended = true
        var focused = first
        manager.move(.topLeft, on: displays) { focused }
        first.isFocused = false
        focused = second
        drain()
        precondition(first.writes.isEmpty && second.writes.isEmpty)

        first.isFocused = true
        queue.isSuspended = true
        manager.move(.left, on: displays) { first }
        manager.cancel()
        drain()
        precondition(first.writes.isEmpty)

        queue.isSuspended = true
        manager.move(.right, on: displays) { first }
        first.access = false
        drain()
        precondition(first.writes.isEmpty)
        manager.move(.right, on: displays) { preconditionFailure("Window queried without access") }

        first.access = true
        first.afterMove = { [weak first] in first?.access = false }
        manager.move(.bottomRight, on: displays) { first }
        drain()
        precondition(first.writes == ["move"])

        first.access = true
        first.afterMove = nil
        queue.isSuspended = true
        manager.move(.left, on: displays) { first }
        manager.move(.topRight, on: displays) { second }
        drain()
        precondition(first.writes == ["move"])
        precondition(second.bounds == WindowPlacement.topRight.target(in: TestWindow.area))
    }
}
