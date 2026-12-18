import AppKit
import SwiftUI

/// The app you open from Applications: makes folders and lists the ones you have.
final class ManagerAppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private let model = ManagerModel()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMenu()
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 440),
                              styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
                              backing: .buffered, defer: false)
        window.title = "Dock Folders"
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ManagerView(model: model))
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate()
        model.refreshFolderApps()

        // Debug aid: DF_SNAPSHOT=/path.png writes the window's contents to a PNG.
        if let path = ProcessInfo.processInfo.environment["DF_SNAPSHOT"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                guard let view = window.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds),
                      let context = NSGraphicsContext(bitmapImageRep: rep) else { return }
                // Render the layer tree: List and other AppKit-backed pieces don't show up in cacheDisplay.
                context.cgContext.setFillColor(NSColor.windowBackgroundColor.cgColor)
                context.cgContext.fill(view.bounds)
                if !view.isFlipped {
                    view.layer?.render(in: context.cgContext)
                } else {
                    context.cgContext.translateBy(x: 0, y: view.bounds.height)
                    context.cgContext.scaleBy(x: 1, y: -1)
                    view.layer?.render(in: context.cgContext)
                }
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationDidBecomeActive(_ notification: Notification) {
        model.reload()
    }

    @objc func newFolder(_ sender: Any?) {
        model.newFolder()
    }

    private func makeMenu() -> NSMenu {
        let main = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About Dock Folders", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide Dock Folders", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        appMenu.addItem(withTitle: "Quit Dock Folders", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        main.addItem(appItem)

        let fileItem = NSMenuItem()
        let fileMenu = NSMenu(title: "File")
        let new = fileMenu.addItem(withTitle: "New Folder…", action: #selector(newFolder(_:)), keyEquivalent: "n")
        new.target = self
        fileMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        fileItem.submenu = fileMenu
        main.addItem(fileItem)
        return main
    }
}

@Observable
final class ManagerModel {
    struct Row: Identifiable {
        var config: FolderConfig
        var isPinned: Bool
        var icon: NSImage
        var id: String { config.id }
    }

    var rows: [Row] = []
    var isWorking = false

    init() {
        reload()
    }

    func reload() {
        rows = FolderStore.all().map { config in
            let items = config.items.compactMap(FolderItem.init(path:))
            return Row(config: config, isPinned: DockPrefs.isPinned(id: config.id),
                       icon: IconRenderer.glassTile(items: items))
        }
    }

    /// Brings every folder's app up to date with this version, restarting any that changed.
    func refreshFolderApps() {
        let configs = FolderStore.all()
        Installer.queue.async {
            for config in configs {
                guard let result = try? Installer.install(config), result.executableChanged else { continue }
                let running = NSRunningApplication.runningApplications(
                    withBundleIdentifier: Installer.bundleIdentifier(for: config.id))
                if !running.isEmpty { Installer.launchQuietly(result.appURL, afterQuitting: running) }
            }
        }
    }

    func newFolder(with paths: [String]? = nil) {
        guard let paths else {
            FolderActions.chooseItems(message: "Choose apps for the new folder") { [weak self] chosen in
                if !chosen.isEmpty { self?.newFolder(with: chosen) }
            }
            return
        }
        guard !paths.isEmpty else { return }
        run { _ = try? FolderActions.createFolder(paths: paths, addToDock: true) }
    }

    func addToDock(_ row: Row) {
        run {
            guard let result = try? Installer.install(row.config) else { return }
            FolderActions.addToDock(result.appURL, id: row.config.id)
        }
    }

    func delete(_ row: Row) {
        run {
            let wasPinned = DockPrefs.isPinned(id: row.config.id)
            DockPrefs.unpin(id: row.config.id)
            Installer.delete(id: row.config.id)
            if wasPinned { DockPrefs.restartDock() }
        }
    }

    func open(_ row: Row) {
        if let app = Paths.appURL(for: row.config.id) { NSWorkspace.shared.open(app) }
    }

    private func run(_ work: @escaping () -> Void) {
        isWorking = true
        Installer.queue.async {
            work()
            DispatchQueue.main.async {
                self.isWorking = false
                self.reload()
            }
        }
    }
}

struct ManagerView: View {
    var model: ManagerModel
    @State private var isDropTarget = false
    @State private var pendingDelete: ManagerModel.Row?

    var body: some View {
        VStack(spacing: 0) {
            if model.rows.isEmpty {
                ContentUnavailableView {
                    Label("No Folders Yet", systemImage: "square.grid.3x3")
                } description: {
                    Text("Make a folder and it appears in your Dock. Click it to open, just like on iPhone.")
                }
                .frame(maxHeight: .infinity)
            } else {
                List(model.rows) { row in
                    HStack(spacing: 12) {
                        Image(nsImage: row.icon)
                            .resizable()
                            .frame(width: 44, height: 44)
                            .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous).inset(by: 4))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(row.config.name).font(.headline)
                            Text(subtitle(for: row)).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !row.isPinned {
                            Button("Add to Dock") { model.addToDock(row) }
                        }
                        Menu {
                            Button("Open") { model.open(row) }
                            Divider()
                            Button("Delete Folder…", role: .destructive) { pendingDelete = row }
                        } label: {
                            Image(systemName: "ellipsis")
                        }
                        .menuStyle(.borderlessButton)
                        .menuIndicator(.hidden)
                        .fixedSize()
                        .accessibilityLabel("More")
                    }
                    .padding(.vertical, 4)
                }
            }

            Divider()
            HStack {
                Text("Adding or deleting a folder restarts the Dock for a moment.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer()
                if model.isWorking { ProgressView().controlSize(.small) }
                Button("New Folder…", systemImage: "plus") { model.newFolder() }
                    .buttonStyle(.glassProminent)
                    .disabled(model.isWorking)
            }
            .padding(14)
        }
        .frame(minWidth: 400, minHeight: 440)
        .overlay {
            if isDropTarget {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 3)
                    .padding(4)
            }
        }
        // Drop apps on the window to make a folder from them.
        .dropDestination(for: URL.self) { urls, _ in
            let paths = urls.filter(\.isFileURL).map(\.path)
            guard !paths.isEmpty else { return false }
            model.newFolder(with: paths)
            return true
        } isTargeted: { isDropTarget = $0 }
        .confirmationDialog("Delete this folder?", item: $pendingDelete) { row in
            Button("Delete “\(row.config.name)”", role: .destructive) { model.delete(row) }
        } message: { _ in
            Text("The folder leaves your Dock. The apps inside it are not touched.")
        }
    }

    private func subtitle(for row: ManagerModel.Row) -> String {
        let count = row.config.items.count
        let items = count == 1 ? "1 item" : "\(count) items"
        return row.isPinned ? items : "\(items) · not in Dock"
    }
}
