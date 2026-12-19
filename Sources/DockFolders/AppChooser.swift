import AppKit
import SwiftUI

// The app's own "choose apps" window.
//
// The standard Open dialog comes from a system service, and merely creating one blocks the app
// until that service answers: over a minute on a busy Mac, with the app frozen the whole time.
// This window lists the installed apps itself, so it is on screen at once. "Browse…" still
// reaches the standard dialog for anything that is not in the list.

/// One thing the chooser can offer.
struct ChoosableApp: Identifiable, Equatable {
    let id: String      // its path
    let name: String

    init(path: String) {
        id = path
        var display = FileManager.default.displayName(atPath: (path as NSString).resolvingSymlinksInPath)
        if display.hasSuffix(".app") { display.removeLast(4) }
        name = display
    }
}

/// Finds the apps on this Mac by reading folders, without asking any system service.
enum AppCatalog {
    /// Apps in the usual places plus `extra` (the Dock's apps and the running ones, which covers
    /// most apps kept somewhere unusual), sorted by name.
    static func load(extra: [String]) -> [ChoosableApp] {
        let fm = FileManager.default
        var paths: [String] = []
        func scan(_ dir: String, depth: Int) {
            guard let names = try? fm.contentsOfDirectory(atPath: dir) else { return }
            for name in names where !name.hasPrefix(".") {
                let path = dir + "/" + name
                if name.hasSuffix(".app") {
                    paths.append(path)
                } else if depth > 0 {
                    var isDirectory: ObjCBool = false
                    if fm.fileExists(atPath: path, isDirectory: &isDirectory), isDirectory.boolValue {
                        scan(path, depth: depth - 1)
                    }
                }
            }
        }
        scan("/Applications", depth: 1)
        scan("/System/Applications", depth: 1)
        scan(fm.homeDirectoryForCurrentUser.path + "/Applications", depth: 1)
        paths += extra

        // Leave out Dock Folders itself and the small apps that stand for its folders.
        let folders = Paths.root.path + "/"
        var seen = Set<String>()
        return paths.compactMap { path -> ChoosableApp? in
            let resolved = (path as NSString).resolvingSymlinksInPath
            guard resolved.hasSuffix(".app"), !resolved.hasPrefix(folders),
                  (resolved as NSString).lastPathComponent != "Dock Folders.app",
                  fm.fileExists(atPath: resolved), seen.insert(resolved).inserted else { return nil }
            return ChoosableApp(path: path)
        }
        .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

@Observable
final class AppChooserModel {
    let message: String
    var apps: [ChoosableApp] = []
    /// Chosen paths, in the order they were picked: that is the order they get in the folder.
    var selection: [String] = []
    var query = ""
    var isLoading = true
    var isBrowsing = false

    @ObservationIgnored var onFinish: ([String]) -> Void = { _ in }
    @ObservationIgnored var onBrowse: () -> Void = {}
    @ObservationIgnored private var icons: [String: NSImage] = [:]

    init(message: String) {
        self.message = message
    }

    var visibleApps: [ChoosableApp] {
        let wanted = query.trimmingCharacters(in: .whitespaces)
        return wanted.isEmpty ? apps : apps.filter { $0.name.localizedCaseInsensitiveContains(wanted) }
    }

    var selectionLabel: String {
        switch selection.count {
        case 0: "Nothing selected"
        case 1: "1 selected"
        default: "\(selection.count) selected"
        }
    }

    func load() {
        var extra = DockPrefs.appPaths()
        extra += NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { $0.bundleURL?.path }
        DispatchQueue.global(qos: .userInitiated).async {
            let found = AppCatalog.load(extra: extra)
            DispatchQueue.main.async {
                // Anything added by hand while the list was loading stays in it.
                let added = self.apps.filter { app in !found.contains { $0.id == app.id } }
                self.apps = Self.sorted(found + added)
                self.isLoading = false
            }
        }
    }

    func icon(for app: ChoosableApp) -> NSImage {
        if let icon = icons[app.id] { return icon }
        let icon = NSWorkspace.shared.icon(forFile: (app.id as NSString).resolvingSymlinksInPath)
        icons[app.id] = icon
        return icon
    }

    func isSelected(_ app: ChoosableApp) -> Bool {
        selection.contains(app.id)
    }

    func toggle(_ app: ChoosableApp) {
        if let index = selection.firstIndex(of: app.id) {
            selection.remove(at: index)
        } else {
            selection.append(app.id)
        }
    }

    /// Things picked in the standard dialog or dropped on the window: listed if new, and selected.
    func add(paths: [String]) {
        var list = apps
        for path in paths where FileManager.default.fileExists(atPath: path) {
            if !list.contains(where: { $0.id == path }) { list.append(ChoosableApp(path: path)) }
            if !selection.contains(path) { selection.append(path) }
        }
        apps = Self.sorted(list)
    }

    private static func sorted(_ apps: [ChoosableApp]) -> [ChoosableApp] {
        apps.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}

struct AppChooserView: View {
    var model: AppChooserModel
    @FocusState private var searchFocused: Bool

    private let columns = [GridItem(.adaptive(minimum: 96, maximum: 140), spacing: 4)]

    var body: some View {
        @Bindable var model = model
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                Text(model.message)
                    .font(.headline)
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search", text: $model.query)
                        .textFieldStyle(.plain)
                        .focused($searchFocused)
                        .onSubmit { if !model.selection.isEmpty { model.onFinish(model.selection) } }
                    if !model.query.isEmpty {
                        Button { model.query = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Clear Search")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.top, 14)
            .padding(.bottom, 12)

            Divider()
            list
            Divider()

            HStack(spacing: 10) {
                Button("Browse…") { model.onBrowse() }
                    .disabled(model.isBrowsing)
                    .help("Choose something that is not in this list. The standard file dialog can take a while to open on a busy Mac.")
                if model.isBrowsing {
                    ProgressView().controlSize(.small)
                    Text("Opening the file dialog…")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.selectionLabel)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                Button("Cancel") { model.onFinish([]) }
                    .keyboardShortcut(.cancelAction)
                Button("Add") { model.onFinish(model.selection) }
                    .buttonStyle(.glassProminent)
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.selection.isEmpty)
            }
            .padding(14)
        }
        .frame(minWidth: 480, minHeight: 380)
        .onAppear { searchFocused = true }
        // Apps dragged in from Finder are added to the list and selected.
        .dropDestination(for: URL.self) { urls, _ in
            let paths = urls.filter(\.isFileURL).map(\.path)
            guard !paths.isEmpty else { return false }
            model.add(paths: paths)
            return true
        }
    }

    @ViewBuilder private var list: some View {
        let apps = model.visibleApps
        if model.isLoading && apps.isEmpty {
            ProgressView()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if apps.isEmpty {
            ContentUnavailableView.search(text: model.query)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 4) {
                    ForEach(apps) { app in
                        AppChooserCell(name: app.name, icon: model.icon(for: app), isSelected: model.isSelected(app)) {
                            model.toggle(app)
                        }
                    }
                }
                .padding(12)
            }
        }
    }
}

private struct AppChooserCell: View {
    let name: String
    let icon: NSImage
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 52, height: 52)
                    .overlay(alignment: .bottomTrailing) {
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .symbolRenderingMode(.palette)
                                .foregroundStyle(.white, Color.accentColor)
                                .font(.system(size: 18, weight: .semibold))
                                .background(Circle().fill(.background).padding(2))
                                .offset(x: 5, y: 4)
                        }
                    }
                Text(name)
                    .font(.caption)
                    .multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity)
            .background(isSelected ? AnyShapeStyle(Color.accentColor.opacity(0.2)) : AnyShapeStyle(.clear),
                        in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Owns the chooser's window and reports the outcome exactly once.
final class AppChooserController: NSObject, NSWindowDelegate {
    private let window: NSWindow
    private let model: AppChooserModel
    private var completion: (([String]) -> Void)?

    init(message: String, completion: @escaping ([String]) -> Void) {
        model = AppChooserModel(message: message)
        self.completion = completion
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 640, height: 560),
                          styleMask: [.titled, .closable, .resizable],
                          backing: .buffered, defer: false)
        super.init()
        window.title = "Choose Apps"
        window.isReleasedWhenClosed = false
        // A folder has no windows of its own to sit above, so float the chooser where it can't
        // get lost behind another app.
        window.level = .modalPanel
        window.hidesOnDeactivate = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: AppChooserView(model: model))
        window.setContentSize(NSSize(width: 640, height: 560))

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main
        if let visible = screen?.visibleFrame {
            window.setFrameOrigin(NSPoint(x: visible.midX - window.frame.width / 2,
                                          y: visible.midY - window.frame.height / 2))
        }

        model.onFinish = { [weak self] paths in self?.finish(paths) }
        model.onBrowse = { [weak self] in self?.browse() }
        model.load()
    }

    func show() {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func finish(_ paths: [String]) {
        guard let completion else { return }
        self.completion = nil
        window.orderOut(nil)
        completion(paths)
    }

    func windowWillClose(_ notification: Notification) {
        finish([])
    }

    /// The standard Open dialog, for things the list does not have.
    private func browse() {
        guard !model.isBrowsing else { return }
        model.isBrowsing = true
        // Creating the dialog can block for a long while; let "Opening…" get on screen first.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [self] in
            let panel = NSOpenPanel()
            panel.message = model.message
            panel.prompt = "Choose"
            panel.allowsMultipleSelection = true
            panel.canChooseDirectories = true
            panel.canChooseFiles = true
            panel.treatsFilePackagesAsDirectories = false
            panel.directoryURL = URL(fileURLWithPath: "/Applications")
            panel.level = .modalPanel
            panel.hidesOnDeactivate = false
            panel.begin { [self] response in
                model.isBrowsing = false
                if response == .OK { model.add(paths: panel.urls.map(\.path)) }
                if completion != nil { show() }
            }
            NSApp.activate()
            panel.makeKeyAndOrderFront(nil)
        }
    }
}
