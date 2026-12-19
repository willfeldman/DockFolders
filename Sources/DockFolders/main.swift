import AppKit

// One executable, two roles. Inside a folder's bundle (which carries a DFFolderID) it is that
// folder; anywhere else it is the main Dock Folders app.

let arguments = CommandLine.arguments

// Command-line helpers, mostly for scripting and tests.
if let index = arguments.firstIndex(of: "--create"), arguments.count > index + 2 {
    // --create <name> <path>…   Makes a folder without touching the Dock.
    let name = arguments[index + 1]
    let paths = Array(arguments[(index + 2)...])
    do {
        let config = try FolderActions.createFolder(paths: paths, name: name, addToDock: false)
        print(config.id)
        print(Paths.appURL(for: config.id)?.path ?? "")
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("error: \(error)\n".utf8))
        exit(1)
    }
}
if let index = arguments.firstIndex(of: "--add-to-dock"), arguments.count > index + 1 {
    // --add-to-dock <id>…   Pins one or more folders to the Dock. Restarts the Dock once.
    var folders: [(appURL: URL, id: String)] = []
    for id in arguments[(index + 1)...].prefix(while: { !$0.hasPrefix("--") }) {
        guard let config = FolderStore.load(id: id), let result = try? Installer.install(config) else {
            FileHandle.standardError.write(Data("error: no folder with id \(id)\n".utf8))
            exit(1)
        }
        folders.append((appURL: result.appURL, id: id))
    }
    FolderActions.addToDock(folders)
    exit(0)
}
if arguments.contains("--refresh") {
    // --refresh   Brings every folder's bundle up to date with this build.
    for config in FolderStore.all() {
        if let result = try? Installer.install(config) {
            print("\(config.name): \(result.executableChanged ? "updated" : "current")")
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: Installer.bundleIdentifier(for: config.id))
            if result.executableChanged, !running.isEmpty {
                Installer.launchQuietly(result.appURL, afterQuitting: running)
            }
        }
    }
    exit(0)
}
if let index = arguments.firstIndex(of: "--make-app-icon"), arguments.count > index + 1 {
    // --make-app-icon <file.icns>   Used by build.sh.
    do {
        try IconRenderer.writeICNS(IconRenderer.appIcon(), to: URL(fileURLWithPath: arguments[index + 1]))
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("error: \(error)\n".utf8))
        exit(1)
    }
}
if arguments.contains("--list") {
    for config in FolderStore.all() {
        print("\(config.id)\t\(config.name)\t\(config.items.count) items\t\(DockPrefs.isPinned(id: config.id) ? "in Dock" : "not in Dock")")
    }
    exit(0)
}

let application = NSApplication.shared
let delegate: NSApplicationDelegate
if let id = Bundle.main.object(forInfoDictionaryKey: "DFFolderID") as? String {
    delegate = FolderAppDelegate(id: id)
} else {
    delegate = ManagerAppDelegate()
}
application.delegate = delegate
application.run()
