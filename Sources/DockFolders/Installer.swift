import AppKit

/// Builds and updates the small app bundle that stands for one folder in the Dock.
///
/// Each folder lives in its own directory:
///   ~/Library/Application Support/Dock Folders/<id>/<Name>.app   — what the Dock shows
///   ~/Library/Application Support/Dock Folders/<id>/folder.json  — its name and contents
enum Installer {
    static let executableName = "DockFolders"
    static let pluginBundleName = "FolderTile.docktileplugin"
    static let pluginExecutableName = "FolderTile"

    /// Bundle work is slow-ish (icon files, code signing), so it runs here, one job at a time.
    static let queue = DispatchQueue(label: "local.dockfolders.installer", qos: .userInitiated)

    static func bundleIdentifier(for id: String) -> String { "local.dockfolders.folder.\(id)" }
    static func urlScheme(for id: String) -> String { "dockfolder-\(id)" }
    static func tileNotification(for id: String) -> Notification.Name { .init("local.dockfolders.tile.\(id)") }

    static func fileName(for name: String) -> String {
        let cleaned = name.replacingOccurrences(of: "/", with: "-")
            .replacingOccurrences(of: ":", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty || cleaned.hasPrefix(".") ? "Folder" : cleaned
    }

    struct Result {
        var appURL: URL
        var executableChanged: Bool
        var moved: Bool
    }

    /// Creates the folder's bundle, or brings an existing one up to date with `config`.
    @discardableResult
    static func install(_ config: FolderConfig) throws -> Result {
        let fm = FileManager.default
        let dir = Paths.directory(for: config.id)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        let name = fileName(for: config.name)
        let app = dir.appendingPathComponent(name + ".app", isDirectory: true)
        var moved = false
        if let existing = Paths.appURL(for: config.id), existing.lastPathComponent != app.lastPathComponent {
            try fm.moveItem(at: existing, to: app)
            moved = true
        }

        let contents = app.appendingPathComponent("Contents")
        let macOS = contents.appendingPathComponent("MacOS")
        let resources = contents.appendingPathComponent("Resources")
        let plugin = contents.appendingPathComponent("PlugIns").appendingPathComponent(pluginBundleName)
        let pluginMacOS = plugin.appendingPathComponent("Contents/MacOS")
        for url in [macOS, resources, pluginMacOS] {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
        }

        // Code: copied from whichever app is running this (the main app, or another folder).
        var executableChanged = false
        if let source = Bundle.main.executableURL {
            executableChanged = try copyIfDifferent(source, to: macOS.appendingPathComponent(executableName))
            let pluginSource = Bundle.main.bundleURL
                .appendingPathComponent("Contents/PlugIns/\(pluginBundleName)/Contents/MacOS/\(pluginExecutableName)")
            try copyIfDifferent(pluginSource, to: pluginMacOS.appendingPathComponent(pluginExecutableName))
        }

        try writePlist(pluginInfo(for: config), to: plugin.appendingPathComponent("Contents/Info.plist"))
        try writePlist(appInfo(for: config, name: name), to: contents.appendingPathComponent("Info.plist"))

        // Icons: the bundle icon (for Finder and as the Dock's fallback) and the glass tile the plug-in draws.
        let items = config.items.compactMap(FolderItem.init(path:))
        try IconRenderer.writeICNS(IconRenderer.bundleIcon(items: items), to: resources.appendingPathComponent("AppIcon.icns"))
        try IconRenderer.writePNG(IconRenderer.glassTile(items: items), pixels: 512, to: resources.appendingPathComponent("tile.png"))

        try FolderStore.save(config)

        sign(plugin)
        sign(app)
        try? fm.setAttributes([.modificationDate: Date()], ofItemAtPath: app.path)
        LSRegisterURL(app as CFURL, true)
        DistributedNotificationCenter.default().postNotificationName(
            tileNotification(for: config.id), object: nil, userInfo: nil, deliverImmediately: true)

        return Result(appURL: app, executableChanged: executableChanged, moved: moved)
    }

    static func delete(id: String) {
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: bundleIdentifier(for: id)) {
            app.terminate()
        }
        try? FileManager.default.removeItem(at: Paths.directory(for: id))
    }

    /// Starts (or restarts) a folder's app in the background without showing its panel.
    static func launchQuietly(_ appURL: URL, afterQuitting running: [NSRunningApplication] = []) {
        running.forEach { $0.terminate() }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "sleep 0.6; /usr/bin/open -g \"$0\" --args --quiet", appURL.path]
        try? task.run()
    }

    // MARK: Pieces

    @discardableResult
    private static func copyIfDifferent(_ source: URL, to destination: URL) throws -> Bool {
        let fm = FileManager.default
        guard fm.fileExists(atPath: source.path) else { return false }
        if source.standardizedFileURL.path == destination.standardizedFileURL.path { return false }
        if fm.fileExists(atPath: destination.path) {
            if fm.contentsEqual(atPath: source.path, andPath: destination.path) { return false }
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: source, to: destination)
        return true
    }

    private static func writePlist(_ dictionary: [String: Any], to url: URL) throws {
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
        if (try? Data(contentsOf: url)) == data { return }
        try data.write(to: url, options: .atomic)
    }

    private static func appInfo(for config: FolderConfig, name: String) -> [String: Any] {
        [
            "CFBundleIdentifier": bundleIdentifier(for: config.id),
            "CFBundleName": name,
            "CFBundleDisplayName": name,
            "CFBundleExecutable": executableName,
            "CFBundleIconFile": "AppIcon",
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "CFBundleInfoDictionaryVersion": "6.0",
            "LSMinimumSystemVersion": "27.0",
            "LSUIElement": true,                    // no Dock dot, no ⌘-Tab entry, no menu bar
            "NSHighResolutionCapable": true,
            "NSPrincipalClass": "NSApplication",
            "NSDockTilePlugIn": pluginBundleName,
            "DFFolderID": config.id,
            "CFBundleURLTypes": [[
                "CFBundleURLName": bundleIdentifier(for: config.id),
                "CFBundleURLSchemes": [urlScheme(for: config.id)],
            ]],
            // Lets apps be dropped on the folder's Dock tile. Claiming only app bundles keeps the
            // folder out of every other file's "Open With" menu.
            "CFBundleDocumentTypes": [[
                "CFBundleTypeName": "Application",
                "CFBundleTypeRole": "Viewer",
                "LSHandlerRank": "Alternate",
                "LSItemContentTypes": ["com.apple.application-bundle"],
            ]],
        ]
    }

    private static func pluginInfo(for config: FolderConfig) -> [String: Any] {
        [
            "CFBundleIdentifier": bundleIdentifier(for: config.id) + ".tile",
            "CFBundleName": "FolderTile",
            "CFBundleExecutable": pluginExecutableName,
            "CFBundlePackageType": "BNDL",
            "CFBundleShortVersionString": "1.0",
            "CFBundleVersion": "1",
            "CFBundleInfoDictionaryVersion": "6.0",
            // The Dock loads every folder's plug-in into one process, so each needs its own class name.
            "NSPrincipalClass": "DFTile_" + config.id.replacingOccurrences(of: "-", with: "_"),
            "DFFolderID": config.id,
            "DFURLScheme": urlScheme(for: config.id),
        ]
    }

    private static func sign(_ url: URL) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        task.arguments = ["--force", "--sign", "-", url.path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        do {
            try task.run()
            task.waitUntilExit()
        } catch {}
    }
}

/// Reads and edits the Dock's list of pinned apps. The Dock only picks up changes when it restarts.
enum DockPrefs {
    private static let domain = "com.apple.dock" as CFString
    private static let key = "persistent-apps" as CFString

    private static func tiles() -> [[String: Any]] {
        CFPreferencesAppSynchronize(domain)
        return (CFPreferencesCopyAppValue(key, domain) as? [[String: Any]]) ?? []
    }

    private static func path(of tile: [String: Any]) -> String? {
        guard let data = tile["tile-data"] as? [String: Any],
              let file = data["file-data"] as? [String: Any],
              let string = file["_CFURLString"] as? String else { return nil }
        return URL(string: string)?.path ?? string
    }

    static func isPinned(id: String) -> Bool {
        let marker = Paths.directory(for: id).path + "/"
        return tiles().contains { path(of: $0)?.hasPrefix(marker) == true }
    }

    static func pin(_ appURL: URL, id: String) {
        var all = tiles()
        let marker = Paths.directory(for: id).path + "/"
        all.removeAll { path(of: $0)?.hasPrefix(marker) == true }
        all.append([
            "tile-type": "file-tile",
            "tile-data": [
                "file-data": ["_CFURLString": appURL.absoluteString, "_CFURLStringType": 15],
                "file-label": appURL.deletingPathExtension().lastPathComponent,
                "file-type": 41,
                "bundle-identifier": Installer.bundleIdentifier(for: id),
                "dock-extra": true,             // tells the Dock this app has a tile plug-in
            ],
        ])
        CFPreferencesSetAppValue(key, all as CFArray, domain)
        CFPreferencesAppSynchronize(domain)
    }

    static func unpin(id: String) {
        let marker = Paths.directory(for: id).path + "/"
        let all = tiles()
        let kept = all.filter { path(of: $0)?.hasPrefix(marker) != true }
        guard kept.count != all.count else { return }
        CFPreferencesSetAppValue(key, kept as CFArray, domain)
        CFPreferencesAppSynchronize(domain)
    }

    /// The Dock saves its own list when asked to quit politely, which would undo our edit,
    /// so it is stopped outright. macOS starts it again at once with the new list.
    static func restartDock() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/killall")
        task.arguments = ["-KILL", "Dock"]
        try? task.run()
        task.waitUntilExit()
    }

    static var orientation: String {
        (CFPreferencesCopyAppValue("orientation" as CFString, domain) as? String) ?? "bottom"
    }

    static var tileSize: CGFloat {
        ((CFPreferencesCopyAppValue("tilesize" as CFString, domain) as? NSNumber)?.doubleValue).map { CGFloat($0) } ?? 48
    }
}

/// Things either the main app or a folder can do.
enum FolderActions {
    /// Asks which apps (or files) to use, then hands their paths to `completion` (empty if
    /// cancelled). The dialog is an ordinary window, not a modal one: the app keeps responding
    /// while it is open, however long the system takes to bring it up.
    static func chooseItems(message: String, completion: @escaping ([String]) -> Void) {
        if chooser != nil {
            showChooser()
            return
        }
        let panel = NSOpenPanel()
        panel.message = message
        panel.prompt = "Add"
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.treatsFilePackagesAsDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        // A folder has no windows of its own to sit above, so float the dialog where it can't
        // get lost behind another app.
        panel.level = .modalPanel
        panel.hidesOnDeactivate = false
        chooser = panel
        panel.begin { response in
            chooser = nil
            completion(response == .OK ? panel.urls.map(\.path) : [])
        }
        showChooser()
    }

    /// True while the "choose apps" dialog is up.
    static var isChoosing: Bool { chooser != nil }

    static func showChooser() {
        NSApp.activate()
        chooser?.makeKeyAndOrderFront(nil)
    }

    static func cancelChooser() {
        chooser?.cancel(nil)
    }

    private static var chooser: NSOpenPanel?

    /// Makes a folder from `paths` and, if asked, pins it to the Dock (which restarts the Dock).
    @discardableResult
    static func createFolder(paths: [String], name: String? = nil, addToDock: Bool) throws -> FolderConfig {
        let config = FolderConfig(id: UUID().uuidString.lowercased(),
                                  name: name ?? FolderStore.suggestedName(for: paths),
                                  items: unique(paths))
        let result = try Installer.install(config)
        if addToDock { FolderActions.addToDock(result.appURL, id: config.id) }
        return config
    }

    /// Pins a folder's app to the Dock and restarts the Dock so it shows up.
    ///
    /// The folder is started in the background first. The Dock only loads a tile plug-in for an
    /// app macOS has seen launch at least once ("trusted for binding" in its log); starting it
    /// here also means the first click on the new tile opens the folder instantly.
    static func addToDock(_ appURL: URL, id: String) {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/open")
        task.arguments = ["-g", appURL.path, "--args", "--quiet"]
        try? task.run()
        task.waitUntilExit()
        Thread.sleep(forTimeInterval: 1)
        DockPrefs.pin(appURL, id: id)
        DockPrefs.restartDock()
    }

    static func unique(_ paths: [String]) -> [String] {
        var seen = Set<String>()
        return paths.filter { seen.insert($0).inserted }
    }
}
