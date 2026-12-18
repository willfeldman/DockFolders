<div align="center">

<img src="docs/icon.png" width="128" alt="Dock Folders icon">

# Dock Folders

**iOS-style folders for your Mac Dock.**

Your iPhone has had them since 2010. Your Mac was feeling left out.

<img src="docs/demo.webp" width="800" alt="Screen recording of a Mac Dock: a folder tile opens into a glass 3 by 3 grid of apps, one app is launched, then the folder is edited and renamed">

</div>

## Install

Paste this into Terminal:

```bash
curl -fsSL https://raw.githubusercontent.com/willfeldman/DockFolders/main/install.sh | bash
```

That's the whole thing. It downloads the app, puts it in Applications and opens it. Run the same line again any time to update.

Needs **macOS 27 or later** on a Mac with **Apple silicon**.

## What you get

- 🗂️ **Folders that live in the Dock.** A glass tile with a 3×3 grid of tiny app icons, as on iOS.
- 🫧 **Opens like iOS.** Click the tile and a Liquid Glass folder springs out of it. Click an app to launch it, click anywhere else to put the folder away.
- 🫨 **Jiggle mode.** Press and hold any app. Everything wiggles, minus badges appear, and you can drag apps into a new order.
- ✏️ **Rename in place.** Click the folder's name and type.
- ➕ **Add apps three ways.** Drop them on the tile, press **+** in jiggle mode, or right-click the tile and choose **Add Apps…**
- 📄 **Pages.** More than nine apps? Swipe to the next page, or click the dots.
- ⌨️ **Keyboard.** Arrow keys to pick, Return to launch, Escape to close.
- 🪶 **Light.** No menu bar icon, no login item, nothing to configure. A closed folder is one small idle process.

## Using it

1. Open **Dock Folders** from Applications and click **New Folder…**
2. Pick some apps. The folder appears at the end of your Dock, named after what you put in it.
3. Click it.

Adding or deleting a folder restarts the Dock for a second, because that is the only moment the Dock re-reads its list. Everything else (adding apps, renaming, reordering) happens live.

Right-click a folder's tile for **Edit Folder**, **Add Apps…** and **New Folder…**

## How it works

The Dock only holds apps, files and stacks. So each folder *is* an app, a very small one that Dock Folders builds for you:

- **A folder is a tiny background app.** No Dock dot, no menu bar, no ⌘-Tab entry. Clicking its tile is "reopen this app", which shows or hides the folder.
- **The glass tile is a Dock tile plug-in.** macOS puts any icon that isn't a full opaque square on a gray plate, so a see-through icon file can't work. A small Objective-C plug-in draws the tile inside the Dock instead, and redraws it when the folder changes.
- **The open folder is one see-through panel**, drawn in SwiftUI with Liquid Glass, sitting just under the Dock so the Dock stays clickable.
- **It gets out of your way.** An open folder covers the screen so a click anywhere can close it. If a folder ever stops responding while it's open, a watchdog quits it within about five seconds, so it can't hold your screen hostage.

The whole thing is about 1,700 lines of Swift and 130 of Objective-C. Start with [`FolderPanel.swift`](Sources/DockFolders/FolderPanel.swift), [`FolderView.swift`](Sources/DockFolders/FolderView.swift), [`Installer.swift`](Sources/DockFolders/Installer.swift) and [`FolderTile.m`](Plugin/FolderTile.m).

## Build it yourself

With Xcode 27 or its command line tools installed:

```bash
git clone https://github.com/willfeldman/DockFolders.git
```

```bash
cd DockFolders && ./build.sh install
```

`./build.sh` alone builds `build/Dock Folders.app` without installing it.

## Good to know

- **No notification badges** on the mini icons. macOS doesn't share other apps' badge counts.
- **The first click after a restart takes a moment**, while the folder wakes up.
- **The app is not notarized.** It is signed on the machine that built it, and each folder is signed on your Mac when it is made. The installer above downloads with `curl`, so macOS won't ask about it. If you download the zip in a browser instead, macOS will ask you to approve it in System Settings › Privacy & Security.
- **It edits your Dock's list** to pin and unpin folders, and nothing else.

## Uninstall

1. Open **Dock Folders**, and for each folder choose **…** › **Delete Folder…**
2. Drag **Dock Folders** from Applications to the Trash.

To clear the last traces, delete `~/Library/Application Support/Dock Folders`.

## About the demo

The clip above is a real screen recording of a Mac, captured at 60 fps: the real Dock, a real folder and the real pointer. The full-quality video is [`docs/demo.mp4`](docs/demo.mp4).

It was recorded hands-free. Claude moved the pointer, and each click was fired at the pointer's position through the app's own test hooks, so the rename shows the new name landing instead of being typed. The edit adds the zooms, captions and end card, speeds up the pointer's travel and cuts the waiting.

## License

[MIT](LICENSE). Not affiliated with Apple. macOS, iOS and Dock are trademarks of Apple Inc.
