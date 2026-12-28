import Foundation

extension NewFile {
    func create(in directory: URL, templates: URL) throws -> URL {
        let contents: Data
        switch self {
        case .txt, .md: contents = Data()
        case .docx, .xlsx, .pptx:
            contents = try Data(contentsOf: templates.appendingPathComponent("Blank.\(rawValue)"))
            guard contents.starts(with: [0x50, 0x4b, 0x03, 0x04]) else { throw CocoaError(.fileReadCorruptFile) }
        }

        // Publish the completed file in one operation, even if two actions race for the same name.
        let staged = directory.appendingPathComponent(".notdot-\(UUID().uuidString)")
        try contents.write(to: staged, options: .withoutOverwriting)
        var published = false
        defer { if !published { _ = unlink(staged.path) } }
        for index in 1...10000 {
            let suffix = index == 1 ? "" : " \(index)"
            let file = directory.appendingPathComponent("\(baseName)\(suffix).\(rawValue)")
            if renamex_np(staged.path, file.path, UInt32(RENAME_EXCL)) == 0 {
                published = true
                return file
            }
            let code = errno
            if code == EEXIST { continue }
            // Some network file systems lack exclusive rename support.
            if code == ENOTSUP || code == EINVAL {
                do {
                    try contents.write(to: file, options: .withoutOverwriting)
                    return file
                } catch CocoaError.fileWriteFileExists { continue }
            }
            throw POSIXError(POSIXErrorCode(rawValue: code) ?? .EIO)
        }
        throw CocoaError(.fileWriteFileExists)
    }
}
