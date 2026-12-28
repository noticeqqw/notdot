import AppKit

final class ActionsService: NSObject, NSXPCListenerDelegate, FinderCommand {
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard let requirement = Bundle.main.object(forInfoDictionaryKey: "FinderClientRequirement") as? String
        else { return false }
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with: FinderCommand.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func perform(_ action: String, path: String, isItem: Bool, reply: @escaping (String?) -> Void) {
        do {
            let directory = try FinderActions.directory(path: path, isItem: isItem)
            if action == "terminal" {
                FinderActions.openTerminal(in: directory, reply: reply)
                return
            }
            guard let type = NewFile(rawValue: action), let resources = Bundle.main.resourceURL else {
                reply("Неизвестный формат документа.")
                return
            }
            let file = try type.create(in: directory, templates: resources)
            if directory.path != FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Desktop").path {
                NSWorkspace.shared.activateFileViewerSelecting([file])
            }
            reply(nil)
        } catch {
            reply(error.localizedDescription)
        }
    }
}

let service = ActionsService()
let listener = NSXPCListener.service()
listener.delegate = service
listener.resume()
