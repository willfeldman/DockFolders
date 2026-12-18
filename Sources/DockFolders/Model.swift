import AppKit

/// What a folder is on disk: a name and an ordered list of file paths.
struct FolderConfig: Codable, Equatable {
    var id: String
    var name: String
    var items: [String]
}

/// One thing inside a folder, ready to draw.
struct FolderItem: Identifiable, Equatable {
    let id: String          // the file path
    let name: String
    let icon: NSImage

    var url: URL { URL(fileURLWithPath: id) }

    init?(path: String) {
        let resolved = (path as NSString).resolvingSymlinksInPath
        guard FileManager.default.fileExists(atPath: resolved) else { return nil }
        id = path
        var display = FileManager.default.displayName(atPath: resolved)
        if display.hasSuffix(".app") { display.removeLast(4) }
        name = display
        icon = NSWorkspace.shared.icon(forFile: resolved)
    }

    static func == (a: FolderItem, b: FolderItem) -> Bool { a.id == b.id }
}

enum Paths {
    /// ~/Library/Application Support/Dock Folders — kept out of Spotlight and the Apps list.
    static let root: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("Dock Folders", isDirectory: true)
    }()

    static func directory(for id: String) -> URL {
        root.appendingPathComponent(id, isDirectory: true)
    }

    static func configURL(for id: String) -> URL {
        directory(for: id).appendingPathComponent("folder.json")
    }

    /// The folder's app bundle, wherever its current name puts it.
    static func appURL(for id: String) -> URL? {
        let dir = directory(for: id)
        let contents = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return contents.first { $0.pathExtension == "app" }
    }
}

enum FolderStore {
    static func load(id: String) -> FolderConfig? {
        guard let data = try? Data(contentsOf: Paths.configURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(FolderConfig.self, from: data)
    }

    static func save(_ config: FolderConfig) throws {
        try FileManager.default.createDirectory(at: Paths.directory(for: config.id), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(config).write(to: Paths.configURL(for: config.id), options: .atomic)
    }

    static func all() -> [FolderConfig] {
        let dirs = (try? FileManager.default.contentsOfDirectory(at: Paths.root, includingPropertiesForKeys: nil)) ?? []
        return dirs.compactMap { load(id: $0.lastPathComponent) }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// iOS names a new folder after its first app's category; do the same.
    static func suggestedName(for paths: [String]) -> String {
        for path in paths {
            guard let info = Bundle(path: path)?.infoDictionary,
                  let category = info["LSApplicationCategoryType"] as? String,
                  let last = category.split(separator: ".").last else { continue }
            let words = last.split(separator: "-").map { $0.prefix(1).uppercased() + $0.dropFirst() }
            let name = words.joined(separator: " ")
            if !name.isEmpty { return name }
        }
        return "Folder"
    }
}
