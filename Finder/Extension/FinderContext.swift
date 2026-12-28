import Foundation

struct FinderContext {
    let objects: [URL]
    let container: URL?

    init?(background: Bool, target: URL?, selection: [URL]) {
        if background {
            guard let target, target.isFileURL else { return nil }
            objects = [target]
            container = target
        } else {
            guard !selection.isEmpty, selection.allSatisfy(\.isFileURL) else { return nil }
            objects = selection
            container = nil
        }
    }

    var paths: String { objects.map(\.path).joined(separator: "\n") }

    // Do not query file metadata while Finder is waiting for its menu.
    var target: (url: URL, isItem: Bool)? {
        if let container { return (container, false) }
        let first = objects[0]
        if objects.count == 1 { return (first, true) }
        let parent = first.deletingLastPathComponent()
        guard objects.allSatisfy({ $0.deletingLastPathComponent().path == parent.path }) else { return nil }
        return (parent, false)
    }
}
