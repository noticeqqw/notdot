import Foundation

@main
struct FinderContextTests {
    static func main() throws {
        let fs = FileManager.default
        let root = fs.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let folder = root.appendingPathComponent("Папка 'с пробелами'", isDirectory: true)
        try fs.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fs.removeItem(at: root) }
        let file = folder.appendingPathComponent("Пример.md")
        let other = folder.appendingPathComponent("Пример.txt")
        try Data().write(to: file)
        try Data().write(to: other)
        let link = root.appendingPathComponent("Ссылка")
        try fs.createSymbolicLink(at: link, withDestinationURL: folder)
        let background = FinderContext(background: true, target: root, selection: [file])!
        precondition(background.paths == root.path)
        let destination = background.target?.url
        precondition(destination == root)
        precondition(FinderContext(background: true, target: nil, selection: [file]) == nil)
        precondition(FinderContext(background: false, target: folder, selection: []) == nil)
        for (selection, expected) in [([file], folder), ([folder], folder), ([file, other], folder),
                                      ([link], root), ([link, other], nil)] {
            let item = FinderContext(background: false, target: root, selection: selection)!
            let actual = try item.target.map { try FinderActions.directory(path: $0.url.path, isItem: $0.isItem) }
            precondition(actual?.path == expected?.path)
            precondition(item.paths == selection.map(\.path).joined(separator: "\n"))
        }
        let package = root.appendingPathComponent("Example.app", isDirectory: true)
        try fs.createDirectory(at: package, withIntermediateDirectories: false)
        let parent = try FinderActions.directory(path: package.path, isItem: true)
        precondition(parent.path == root.path)
        for invalid in ["relative", file.path, "/invalid\0name"] {
            precondition((try? FinderActions.directory(path: invalid, isItem: false)) == nil)
        }
        try checkFiles(in: folder)
        print("OK: Finder background, selection, parent folders, symlinks, Unicode paths")
    }

    private static func checkFiles(in directory: URL) throws {
        let fs = FileManager.default
        let templates = URL(fileURLWithPath: "Finder/Service/Templates", isDirectory: true)
        precondition(NewFile.allCases.map(\.rawValue) == ["txt", "md", "docx", "xlsx", "pptx"])
        for type in NewFile.allCases {
            let url = try type.create(in: directory, templates: templates)
            let data = try Data(contentsOf: url)
            if type == .txt || type == .md {
                precondition(data.isEmpty)
            } else {
                let template = try Data(contentsOf: templates.appendingPathComponent("Blank.\(type.rawValue)"))
                precondition(data == template && data.count > 1000)
            }
            let original = Data("Сохранить".utf8)
            try original.write(to: url)
            let next = try type.create(in: directory, templates: templates)
            precondition(next.lastPathComponent == "\(type.baseName) 2.\(type.rawValue)")
            let preserved = try Data(contentsOf: url)
            precondition(preserved == original)
        }
        let missing = directory.appendingPathComponent("missing", isDirectory: true)
        precondition((try? NewFile.docx.create(in: directory, templates: missing)) == nil)
        precondition((try? NewFile.txt.create(in: missing, templates: templates)) == nil)
        let race = directory.appendingPathComponent("race", isDirectory: true)
        try fs.createDirectory(at: race, withIntermediateDirectories: false)
        DispatchQueue.concurrentPerform(iterations: 12) { _ in
            _ = try! NewFile.pptx.create(in: race, templates: templates)
        }
        let files = try fs.contentsOfDirectory(at: race, includingPropertiesForKeys: nil)
        precondition(files.count == 12 && files.allSatisfy { $0.pathExtension == "pptx" })
        let template = try Data(contentsOf: templates.appendingPathComponent("Blank.pptx"))
        for file in files {
            let data = try Data(contentsOf: file)
            precondition(data == template)
        }
        print("OK: five formats, templates, collisions, missing paths, concurrent exclusive creation")
    }
}
