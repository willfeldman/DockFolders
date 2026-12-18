import AppKit

/// An open folder covers the whole screen (that is how a click anywhere closes it), so a folder
/// that stops responding would swallow every click on the Mac. This watches for that from a
/// second thread: if the app has been stuck for several seconds while its folder is showing,
/// it quits, which takes the folder off screen at once, and starts a fresh copy in the background.
final class HangWatchdog {
    static let shared = HangWatchdog()

    /// How long the app may be unresponsive with a folder on screen before it gives up.
    private let limit: TimeInterval = 5
    private let lock = NSLock()
    private var covering = false
    private var started = false

    /// Call on the main thread whenever the folder goes on or off screen.
    func setCovering(_ value: Bool) {
        lock.lock()
        covering = value
        let needsStart = value && !started
        if needsStart { started = true }
        lock.unlock()
        if needsStart { Thread.detachNewThread { [self] in watch() } }
    }

    private var isCovering: Bool {
        lock.lock(); defer { lock.unlock() }
        return covering
    }

    private func watch() {
        Thread.current.name = "Dock Folders hang watchdog"
        while true {
            Thread.sleep(forTimeInterval: 1)
            guard isCovering else { continue }
            let beat = DispatchSemaphore(value: 0)
            DispatchQueue.main.async { beat.signal() }
            // The main thread answers within milliseconds when it is healthy.
            if beat.wait(timeout: .now() + limit) == .timedOut, isCovering {
                NSLog("Dock Folders: folder stopped responding while open; restarting it")
                Installer.launchQuietly(Bundle.main.bundleURL)
                _exit(0)
            }
        }
    }
}
