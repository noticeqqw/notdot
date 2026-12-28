import AppKit
import ImageIO

struct ClipboardEntry: Identifiable, Sendable {
    enum Content: Equatable, Sendable {
        case text(String)
        case files([URL])
        case image(Data, NSPasteboard.PasteboardType)

        static func == (lhs: Content, rhs: Content) -> Bool {
            switch (lhs, rhs) {
            // Swift String equality ignores differences in Unicode normalization.
            case let (.text(a), .text(b)): return a.utf8.elementsEqual(b.utf8)
            case let (.files(a), .files(b)): return a == b
            case let (.image(a, typeA), .image(b, typeB)): return typeA == typeB && a == b
            default: return false
            }
        }

        var byteCount: Int {
            switch self {
            case .text(let string): return string.utf8.count
            case .files(let urls): return urls.reduce(0) { $0 + $1.absoluteString.utf8.count }
            case .image(let data, _): return data.count
            }
        }
    }

    let id = UUID()
    let content: Content
    let title: String
    let byteCount: Int
    var pinned = false
    var isConfidential: Bool

    init?(_ content: Content, isConfidential: Bool = false) {
        self.content = content
        self.isConfidential = isConfidential
        self.byteCount = content.byteCount
        switch content {
        case .text(let string):
            guard !string.isEmpty else { return nil }
            title = String(string.prefix(300)).trimmingCharacters(in: .whitespacesAndNewlines)
        case .files(let urls):
            guard !urls.isEmpty else { return nil }
            title = urls.prefix(5).map(\.lastPathComponent).joined(separator: ", ")
        case .image(let data, _):
            guard let source = Self.imageSource(data),
                  let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = info[kCGImagePropertyPixelWidth] as? Int,
                  let height = info[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0 else { return nil }
            title = "Изображение · \(width) × \(height)"
        }
    }

    private static func imageSource(_ data: Data) -> CGImageSource? {
        CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
    }

    // Only decode images for visible, unmasked rows. No full-size image is retained.
    var preview: CGImage? {
        guard case .image(let data, _) = content, let source = Self.imageSource(data) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceThumbnailMaxPixelSize: 80,
                                       kCGImageSourceCreateThumbnailWithTransform: true,
                                       kCGImageSourceShouldCacheImmediately: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    func matches(_ query: String) -> Bool {
        guard !query.isEmpty else { return true }
        switch content {
        case .text(let text): return text.localizedCaseInsensitiveContains(query)
        case .files(let files): return files.contains { $0.lastPathComponent.localizedCaseInsensitiveContains(query) }
        case .image: return title.localizedCaseInsensitiveContains(query)
        }
    }
}

@MainActor
final class ClipboardHistory: ObservableObject {
    @Published private(set) var entries: [ClipboardEntry] = [] {
        didSet {
            ordered = entries.filter(\.pinned) + entries.filter { !$0.pinned }
            needsBackgroundSearch = entries.reduce(0) { $0 + $1.byteCount } > 128 * 1024
            updateResults()
        }
    }
    @Published var query = "" {
        didSet {
            if selectedID != nil { selectedID = nil }
            if oldValue != query { updateResults() }
        }
    }
    @Published private var selectedID: UUID?
    @Published private(set) var searching = false
    private(set) var results: [ClipboardEntry] = []
    private(set) var searchTask: Task<Void, Never>?

    private var ordered: [ClipboardEntry] = []
    private var needsBackgroundSearch = false

    private func updateResults() {
        searchTask?.cancel()
        searchTask = nil
        if query.isEmpty {
            results = ordered
        } else if !needsBackgroundSearch {
            results = ordered.filter { $0.matches(query) }
        } else {
            // Do not block input or allow Enter to paste a stale match during a long search.
            results = []
            if !searching { searching = true }
            searchTask = Task { [weak self, ordered, query] in
                // Coalesce rapid typing before scanning large clipboard contents.
                do { try await Task.sleep(nanoseconds: 60_000_000) } catch { return }
                let matches = await SearchWorker.shared.search(ordered, query: query)
                guard !Task.isCancelled, let self else { return }
                self.results = matches
                self.searching = false
                self.searchTask = nil
            }
            return
        }
        if searching { searching = false }
    }

    // Keep at most one expensive comparison running as the query changes.
    private actor SearchWorker {
        static let shared = SearchWorker()

        func search(_ entries: [ClipboardEntry], query: String) -> [ClipboardEntry] {
            var matches: [ClipboardEntry] = []
            for entry in entries {
                if Task.isCancelled { return [] }
                if entry.matches(query) { matches.append(entry) }
            }
            return matches
        }
    }

    var selection: ClipboardEntry? {
        let visible = results
        return visible.first { $0.id == selectedID } ?? visible.first
    }

    func move(_ step: Int) {
        let visible = results
        guard !visible.isEmpty else { return }
        let current = visible.firstIndex { $0.id == selectedID } ?? 0
        selectedID = visible[min(max(current + step, 0), visible.count - 1)].id
    }

    private let board: NSPasteboard
    private var lastChange: Int?
    private var timer: Timer?
    private var lastActivity: TimeInterval = 0
    private static let activeInterval: TimeInterval = 0.35
    private static let idleInterval: TimeInterval = 1.0
    private static let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
    private static let privateTypes: Set<NSPasteboard.PasteboardType> = [
        concealed, .init("com.agilebits.onepassword"), .init("com.apple.is-remote-clipboard-private")
    ]
    private static let maxItemBytes = 32 * 1024 * 1024
    private static let maxTotalBytes = 96 * 1024 * 1024

    init(board: NSPasteboard = .general) { self.board = board }

    var denied: Bool {
        if #available(macOS 15.4, *) { return board.accessBehavior == .alwaysDeny }
        return false
    }

    func start() {
        guard timer == nil else { return }
        if lastChange == nil { lastChange = board.changeCount }
        lastActivity = ProcessInfo.processInfo.systemUptime
        schedulePoll(every: Self.activeInterval)
    }

    private func schedulePoll(every interval: TimeInterval) {
        timer?.invalidate()
        let poller = Timer(timeInterval: interval, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.captureChange()
            }
        }
        poller.tolerance = interval * 0.2
        poller.fireDate = Date(timeIntervalSinceNow: interval)
        RunLoop.main.add(poller, forMode: .common)
        timer = poller
    }

    func pause() {
        timer?.invalidate()
        timer = nil
    }

    func stop() {
        pause()
        lastChange = nil
        if !query.isEmpty { query = "" }
        if !entries.isEmpty { entries.removeAll() }
    }

    func captureChange() {
        guard let timer, let lastChange else { return }
        let count = board.changeCount
        let now = ProcessInfo.processInfo.systemUptime
        guard count != lastChange else {
            if timer.timeInterval != Self.idleInterval && now - lastActivity >= 15 {
                schedulePoll(every: Self.idleInterval)
            }
            return
        }
        lastActivity = now
        if timer.timeInterval == Self.idleInterval { schedulePoll(every: Self.activeInterval) }
        self.lastChange = count
        guard !denied, let items = board.pasteboardItems, let item = items.first else { return }
        let isConfidential = items.contains { !Self.privateTypes.isDisjoint(with: $0.types) }

        let content: ClipboardEntry.Content
        if item.types.contains(.fileURL) {
            let urls = items.compactMap { $0.string(forType: .fileURL).flatMap(URL.init(string:)) }
            guard urls.count == items.count, urls.allSatisfy(\.isFileURL) else { return }
            content = .files(urls)
        } else if let type = item.availableType(from: [.png, .tiff]), let data = item.data(forType: type) {
            content = .image(data, type)
        } else if let text = item.string(forType: .string) ?? item.string(forType: .URL) {
            content = .text(text)
        } else { return }
        guard self.timer != nil, count == board.changeCount, self.lastChange == count else { return }
        record(content, isConfidential: isConfidential)
    }

    func record(_ content: ClipboardEntry.Content, isConfidential: Bool = false) {
        guard content.byteCount <= Self.maxItemBytes else { return }
        var updated = entries
        if let index = updated.firstIndex(where: { $0.content == content }) {
            if index == 0 && (!isConfidential || updated[0].isConfidential) { return }
            var existing = updated.remove(at: index)
            // A second copy without a marker must not expose a previously hidden preview.
            existing.isConfidential = existing.isConfidential || isConfidential
            updated.insert(existing, at: 0)
        } else if let entry = ClipboardEntry(content, isConfidential: isConfidential) {
            updated.insert(entry, at: 0)
        } else { return }
        var bytes = updated.reduce(0) { $0 + $1.byteCount }
        while updated.count > 25 || bytes > Self.maxTotalBytes {
            guard let index = updated.lastIndex(where: { !$0.pinned }), index > 0 else { return }
            bytes -= updated.remove(at: index).byteCount
        }
        entries = updated
    }

    func togglePin(_ id: UUID) {
        if let index = entries.firstIndex(where: { $0.id == id }) {
            entries[index].pinned.toggle()
        }
    }

    func remove(_ id: UUID) { entries.removeAll { $0.id == id } }
    func clear() { entries.removeAll { !$0.pinned } }

    func stillOwns(_ token: Int) -> Bool {
        lastChange == token && board.changeCount == token
    }

    var changeToken: Int? { lastChange }

    func copy(_ entry: ClipboardEntry) -> Bool {
        let items: [NSPasteboardItem]
        switch entry.content {
        case .text(let text):
            let item = NSPasteboardItem()
            guard item.setString(text, forType: .string) else { return false }
            items = [item]
        case .files(let urls):
            items = urls.map { _ in NSPasteboardItem() }
            for (item, url) in zip(items, urls) {
                guard item.setString(url.absoluteString, forType: .fileURL) else { return false }
            }
        case .image(let data, let type):
            let item = NSPasteboardItem()
            guard item.setData(data, forType: type) else { return false }
            items = [item]
        }
        if entry.isConfidential {
            for item in items {
                guard item.setData(Data(), forType: Self.concealed) else { return false }
            }
        }
        let change = board.prepareForNewContents(with: entry.isConfidential ? .currentHostOnly : [])
        guard board.writeObjects(items), board.changeCount == change else { return false }
        lastChange = change
        record(entry.content, isConfidential: entry.isConfidential)
        return true
    }
}
