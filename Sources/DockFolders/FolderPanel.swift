import AppKit
import SwiftUI

/// Where the open folder sits in the full-screen panel (top-left origin), and the point it grows from.
struct PanelLayout: Equatable {
    var origin: CGPoint = .zero
    var anchor: UnitPoint = .bottom
}

@Observable
final class FolderModel {
    var config: FolderConfig
    var items: [FolderItem] = []
    var isOpen = false
    var isEditing = false
    var isRenaming = false
    var selection: Int?
    var layout = PanelLayout()

    init(config: FolderConfig) {
        self.config = config
        reload()
    }

    func reload() {
        items = config.items.compactMap(FolderItem.init(path:))
    }

    var pageCount: Int { max(1, Int(ceil(Double(items.count) / Double(Metrics.pageSize)))) }
}

/// Where the Dock is, worked out from the screen's usable area.
struct DockGeometry {
    enum Edge { case bottom, left, right }
    var edge: Edge
    var thickness: CGFloat

    init(screen: NSScreen) {
        let frame = screen.frame, visible = screen.visibleFrame
        let bottom = visible.minY - frame.minY
        let left = visible.minX - frame.minX
        let right = frame.maxX - visible.maxX
        if bottom > 8 {
            edge = .bottom; thickness = bottom
        } else if left > 8 {
            edge = .left; thickness = left
        } else if right > 8 {
            edge = .right; thickness = right
        } else {
            // Dock is hidden (or on another display): fall back to its settings.
            switch DockPrefs.orientation {
            case "left": edge = .left
            case "right": edge = .right
            default: edge = .bottom
            }
            thickness = DockPrefs.tileSize + 26
        }
    }
}

final class FolderPanel: NSPanel {
    weak var controller: FolderPanelController?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        controller?.escape()
    }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) == true { return }
        super.keyDown(with: event)
    }
}

/// Owns the full-screen, see-through panel the open folder is drawn in.
final class FolderPanelController: NSObject {
    let model: FolderModel
    private let panel: FolderPanel
    private var closing = false
    private var needsInstall = false
    private var pendingMove = false
    /// Where the folder last opened, so it comes back in the same spot after the app chooser.
    private var lastPlacement: (screen: NSScreen, layout: PanelLayout)?

    var isVisible: Bool { panel.isVisible && !closing }

    init(config: FolderConfig) {
        model = FolderModel(config: config)
        panel = FolderPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                            backing: .buffered, defer: true)
        super.init()
        panel.controller = self
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        // Just under the Dock, so the Dock stays visible and clickable while a folder is open.
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .ignoresCycle, .transient]
        let host = NSHostingView(rootView: FolderRootView(model: model, controller: self))
        host.sizingOptions = []
        panel.contentView = host
    }

    // MARK: Open and close

    func toggle() {
        if FolderActions.isChoosing {
            FolderActions.showChooser()
        } else if isVisible {
            close()
        } else {
            open()
        }
    }

    /// `inPlace` reopens where the folder last was instead of at the pointer.
    func open(editing: Bool = false, inPlace: Bool = false) {
        let mouse = NSEvent.mouseLocation
        var screen = NSScreen.screens.first { $0.frame.contains(mouse) } ?? NSScreen.main ?? NSScreen.screens[0]
        var layout = Self.layout(on: screen, mouse: mouse)
        if inPlace, let last = lastPlacement, NSScreen.screens.contains(last.screen) {
            (screen, layout) = last
        }
        lastPlacement = (screen, layout)
        closing = false
        model.reload()
        model.layout = layout
        model.selection = nil
        model.isRenaming = false
        model.isEditing = editing || model.items.isEmpty
        if !panel.isVisible { model.isOpen = false }

        panel.setFrame(screen.frame, display: true)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        HangWatchdog.shared.setCovering(true)
        // One turn of the run loop so the closed state is on screen before it springs open.
        DispatchQueue.main.async {
            withAnimation(.spring(response: 0.38, dampingFraction: 0.8)) { self.model.isOpen = true }
        }
    }

    /// Closes the folder. `returnFocus` hands the keyboard back to whichever app had it.
    func close(returnFocus: Bool = true) {
        guard panel.isVisible, !closing else { return }
        closing = true
        model.isRenaming = false
        withAnimation(.easeIn(duration: 0.18)) { model.isOpen = false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            guard self.closing else { return }
            self.hidePanel()
            if returnFocus { NSApp.hide(nil) }
            self.installIfNeeded()
        }
    }

    /// Takes the folder off screen right away, with no animation.
    private func hidePanel() {
        closing = false
        panel.orderOut(nil)
        HangWatchdog.shared.setCovering(false)
        model.isOpen = false
        model.isEditing = false
        model.isRenaming = false
    }

    func appDidResignActive() {
        close(returnFocus: false)
    }

    func escape() {
        if model.isRenaming {
            model.isRenaming = false
        } else if model.isEditing && !model.items.isEmpty {
            withAnimation(.snappy) { model.isEditing = false }
        } else {
            close()
        }
    }

    func handleKey(_ event: NSEvent) -> Bool {
        guard !model.isRenaming, !model.items.isEmpty else { return false }
        let count = model.items.count
        let current = model.selection
        switch event.keyCode {
        case 123: model.selection = max(0, (current ?? 1) - 1)                         // ←
        case 124: model.selection = min(count - 1, (current ?? -1) + 1)                // →
        case 125: model.selection = min(count - 1, (current ?? -Metrics.columns) + Metrics.columns)   // ↓
        case 126: model.selection = max(0, (current ?? Metrics.columns) - Metrics.columns)            // ↑
        case 36, 76:                                                                    // Return, Enter
            guard let current, model.items.indices.contains(current) else { return false }
            launch(model.items[current])
        default:
            return false
        }
        return true
    }

    private static func layout(on screen: NSScreen, mouse: CGPoint) -> PanelLayout {
        let frame = screen.frame
        let dock = DockGeometry(screen: screen)
        let size = CGSize(width: Metrics.cardWidth, height: Metrics.cardHeight)
        let margin = Metrics.screenMargin
        // Usable area, so the folder never slides under the menu bar.
        let top = screen.visibleFrame.maxY - margin

        // How far from the Dock the pointer can be and still count as "at this folder's tile".
        // Generous, because the tile's right-click menu sits above the Dock.
        let reach: CGFloat = 320

        var cardMinX: CGFloat, cardMaxY: CGFloat      // AppKit coordinates (origin bottom-left)
        var tile: CGPoint                              // center of the clicked Dock tile, our best guess

        switch dock.edge {
        case .bottom:
            let onDock = mouse.y <= frame.minY + dock.thickness + reach
            tile = CGPoint(x: onDock ? mouse.x : frame.midX, y: frame.minY + dock.thickness / 2)
            cardMinX = tile.x - size.width / 2
            cardMaxY = frame.minY + dock.thickness + Metrics.gapFromDock + size.height
        case .left:
            let onDock = mouse.x <= frame.minX + dock.thickness + reach
            tile = CGPoint(x: frame.minX + dock.thickness / 2, y: onDock ? mouse.y : frame.midY)
            cardMinX = frame.minX + dock.thickness + Metrics.gapFromDock
            cardMaxY = tile.y + size.height / 2
        case .right:
            let onDock = mouse.x >= frame.maxX - dock.thickness - reach
            tile = CGPoint(x: frame.maxX - dock.thickness / 2, y: onDock ? mouse.y : frame.midY)
            cardMinX = frame.maxX - dock.thickness - Metrics.gapFromDock - size.width
            cardMaxY = tile.y + size.height / 2
        }
        cardMinX = min(max(cardMinX, frame.minX + margin), frame.maxX - size.width - margin)
        cardMaxY = min(max(cardMaxY, frame.minY + margin + size.height), top)

        // Convert to the panel's top-left coordinates.
        let origin = CGPoint(x: cardMinX - frame.minX, y: frame.maxY - cardMaxY)
        let anchor = UnitPoint(x: (tile.x - cardMinX) / size.width, y: (cardMaxY - tile.y) / size.height)
        return PanelLayout(origin: origin, anchor: anchor)
    }

    // MARK: Actions

    func launch(_ item: FolderItem) {
        NSWorkspace.shared.open(URL(fileURLWithPath: (item.id as NSString).resolvingSymlinksInPath))
        close(returnFocus: false)
    }

    func showInFinder(_ item: FolderItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
        close(returnFocus: false)
    }

    func startEditing() {
        withAnimation(.snappy) { model.isEditing = true }
    }

    func stopEditing() {
        withAnimation(.snappy) { model.isEditing = false }
    }

    func remove(_ item: FolderItem) {
        withAnimation(.snappy) { model.items.removeAll { $0.id == item.id } }
        itemsChanged()
    }

    func add(paths: [String]) {
        let known = Set(model.items.map(\.id))
        let fresh = FolderActions.unique(paths).filter { !known.contains($0) }.compactMap(FolderItem.init(path:))
        guard !fresh.isEmpty else { return }
        withAnimation(.snappy) { model.items.append(contentsOf: fresh) }
        itemsChanged()
    }

    func move(_ sources: [String], before target: String?) {
        let moving = Set(sources)
        guard !moving.isEmpty else { return }
        var items = model.items
        let moved = items.filter { moving.contains($0.id) }
        items.removeAll { moving.contains($0.id) }
        let index = target.flatMap { id in items.firstIndex { $0.id == id } } ?? items.endIndex
        items.insert(contentsOf: moved, at: index)
        model.items = items
        itemsChanged()
    }

    func rename(to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        model.isRenaming = false
        guard !trimmed.isEmpty, trimmed != model.config.name else { return }
        model.config.name = trimmed
        pendingMove = true
        try? FolderStore.save(model.config)
        needsInstall = true
    }

    /// The + button and the Dock menu's "Add Apps…": pick more apps with the standard file dialog.
    func chooseItemsToAdd() {
        showChooser(message: "Choose apps to add to “\(model.config.name)”") { [self] paths in
            add(paths: paths)
            open(editing: true, inPlace: true)
        }
    }

    /// The Dock menu's "New Folder…".
    func createNewFolder() {
        showChooser(message: "Choose apps for the new folder") { paths in
            guard !paths.isEmpty else { return }
            Installer.queue.async {
                _ = try? FolderActions.createFolder(paths: paths, addToDock: true)
            }
        }
    }

    /// The folder covers the whole screen, so it always gets out of the way before the app
    /// chooser is asked for. The chooser comes from a system service that can take a long time
    /// to answer when the Mac is busy; the screen must stay usable while it does.
    private func showChooser(message: String, completion: @escaping ([String]) -> Void) {
        hidePanel()
        // A pending rename restarts the folder, which would take the chooser with it; leave that for later.
        if !pendingMove { installIfNeeded() }
        // Next turn of the run loop, so the folder is really off screen first.
        DispatchQueue.main.async {
            FolderActions.chooseItems(message: message, completion: completion)
        }
    }

    /// Saves the list right away (cheap); the Dock icon is rebuilt when the folder closes.
    private func itemsChanged() {
        model.config.items = model.items.map(\.id)
        try? FolderStore.save(model.config)
        needsInstall = true
        if !panel.isVisible { installIfNeeded() }
    }

    private func installIfNeeded() {
        guard needsInstall else { return }
        needsInstall = false
        let config = model.config
        let relaunch = pendingMove
        pendingMove = false
        Installer.queue.async {
            guard let result = try? Installer.install(config) else { return }
            // A renamed folder is a renamed app bundle; start fresh from the new location.
            if relaunch || result.moved {
                DispatchQueue.main.async {
                    Installer.launchQuietly(result.appURL)
                    NSApp.terminate(nil)
                }
            }
        }
    }

    /// Debug aid: a real mouse click (or press-and-hold) at a point measured from the folder's top-left corner.
    func debugClick(at point: CGPoint, hold: TimeInterval) {
        guard let view = panel.contentView else { return }
        let location = CGPoint(x: model.layout.origin.x + point.x,
                               y: view.bounds.height - (model.layout.origin.y + point.y))
        func post(_ type: NSEvent.EventType) {
            guard let event = NSEvent.mouseEvent(with: type, location: location, modifierFlags: [],
                                                 timestamp: ProcessInfo.processInfo.systemUptime,
                                                 windowNumber: panel.windowNumber, context: nil,
                                                 eventNumber: 0, clickCount: 1, pressure: 1) else { return }
            NSApp.postEvent(event, atStart: false)
        }
        post(.leftMouseDown)
        DispatchQueue.main.asyncAfter(deadline: .now() + max(hold, 0.05)) { post(.leftMouseUp) }
    }

    /// Debug aid: blocks the main thread, to exercise the hang watchdog.
    func debugHang(seconds: TimeInterval) {
        Thread.sleep(forTimeInterval: seconds)
    }

    /// Debug aid: writes what the panel is showing to a PNG (glass itself can't be captured this way).
    func snapshot(to url: URL) {
        guard let view = panel.contentView, let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}
