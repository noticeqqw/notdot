import Foundation

enum NewFile: String, CaseIterable {
    case txt, md, docx, xlsx, pptx

    var title: String {
        switch self {
        case .txt: "Текстовый файл"
        case .md: "Файл Markdown"
        case .docx: "Документ Microsoft Word"
        case .xlsx: "Книга Microsoft Excel"
        case .pptx: "Презентация Microsoft PowerPoint"
        }
    }

    var symbol: String {
        switch self {
        case .txt: "doc.plaintext"
        case .md: "doc.text"
        case .docx: "doc.richtext"
        case .xlsx: "tablecells"
        case .pptx: "rectangle.on.rectangle"
        }
    }

    var baseName: String {
        switch self {
        case .txt, .md: "Новый файл"
        case .docx: "Новый документ"
        case .xlsx: "Новая книга"
        case .pptx: "Новая презентация"
        }
    }
}

// One target per request. Never pass shell commands, custom file names or file contents.
@objc protocol FinderCommand {
    func perform(_ action: String, path: String, isItem: Bool, reply: @escaping (String?) -> Void)
}
