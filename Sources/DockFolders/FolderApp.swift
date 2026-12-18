import AppKit

/// The app behind one Dock folder. It has no Dock dot, menu bar or ⌘-Tab entry of its own:
/// clicking its tile sends "reopen", and that shows or hides the folder.
final class FolderAppDelegate: NSObject, NSApplicationDelegate {
    private let id: String
    private var controller: FolderPanelController?
    private var openedByEvent = false

    init(id: String) {
        self.id = id
    }

    func applicationWillFinishLaunching(_ notification: Notification) {
        guard let config = FolderStore.load(id: id) else {
            NSApp.terminate(nil)
            return
        }
        controller = FolderPanelController(config: config)
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--quiet") || openedByEvent { return }
        controller?.open()
    }

    /// A click on the Dock tile while already running.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controller?.toggle()
        return false
    }

    /// Apps dropped on the Dock tile, and commands from the tile's menu.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let controller else { return }
        openedByEvent = true
        let files = urls.filter(\.isFileURL).map(\.path)
        if !files.isEmpty {
            controller.add(paths: files)
            controller.open()
        }
        for url in urls where url.scheme == Installer.urlScheme(for: id) {
            switch url.host() {
            case "edit": controller.open(editing: true)
            case "add": controller.chooseItemsToAdd()
            case "new": controller.createNewFolder()
            case "debug" where ProcessInfo.processInfo.environment["DF_DEBUG"] != nil:
                debug(url, controller)
            default: controller.open()
            }
        }
    }

    /// Test hooks, only live when launched with DF_DEBUG set:
    ///   debug/snapshot?path=/tmp/x.png      debug/click?x=72&y=128&hold=0.6
    ///   debug/rename?name=Work              debug/move?from=0&before=3
    ///   debug/state?path=/tmp/x.txt         debug/key?code=53
    ///   debug/hang?seconds=10               debug/chooser (cancels the app chooser)
    private func debug(_ url: URL, _ controller: FolderPanelController) {
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { query.first { $0.name == name }?.value }
        switch url.lastPathComponent {
        case "snapshot":
            if let path = value("path") { controller.snapshot(to: URL(fileURLWithPath: path)) }
        case "click":
            let point = CGPoint(x: Double(value("x") ?? "") ?? 0, y: Double(value("y") ?? "") ?? 0)
            controller.debugClick(at: point, hold: Double(value("hold") ?? "") ?? 0)
        case "state":
            let model = controller.model
            let text = "open=\(model.isOpen) editing=\(model.isEditing) renaming=\(model.isRenaming) choosing=\(FolderActions.isChoosing) "
                + "selection=\(model.selection.map(String.init) ?? "nil") items=\(model.items.count) pages=\(model.pageCount)\n"
            if let path = value("path") { try? text.write(toFile: path, atomically: true, encoding: .utf8) }
        case "key":
            if let code = UInt16(value("code") ?? ""),
               let event = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [],
                                            timestamp: ProcessInfo.processInfo.systemUptime,
                                            windowNumber: NSApp.keyWindow?.windowNumber ?? 0, context: nil,
                                            characters: "", charactersIgnoringModifiers: "",
                                            isARepeat: false, keyCode: code) {
                NSApp.postEvent(event, atStart: false)
            }
        case "hang":
            controller.debugHang(seconds: Double(value("seconds") ?? "") ?? 10)
        case "chooser":
            FolderActions.cancelChooser()
        case "rename":
            if let name = value("name") { controller.rename(to: name) }
        case "move":
            let items = controller.model.items
            guard let from = Int(value("from") ?? ""), items.indices.contains(from) else { return }
            let before = Int(value("before") ?? "").flatMap { items.indices.contains($0) ? items[$0].id : nil }
            controller.move([items[from].id], before: before)
        default:
            break
        }
    }

    func applicationDidResignActive(_ notification: Notification) {
        controller?.appDidResignActive()
    }
}
