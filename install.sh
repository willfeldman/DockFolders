#!/bin/bash
# Installs (or updates) Dock Folders.
#
#   curl -fsSL https://raw.githubusercontent.com/willfeldman/DockFolders/main/install.sh | bash
#
# It downloads the latest release, puts "Dock Folders.app" in /Applications, brings any folders
# you already have up to date, and opens the app. Nothing else on your Mac is changed.
set -euo pipefail

REPO="willfeldman/DockFolders"
NAME="Dock Folders.app"

if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Dock Folders is a Mac app." >&2; exit 1
fi
version="$(sw_vers -productVersion)"
if [[ "${version%%.*}" -lt 27 ]]; then
    echo "Dock Folders needs macOS 27 or later. This Mac has macOS $version." >&2; exit 1
fi
if [[ "$(uname -m)" != "arm64" ]]; then
    echo "Dock Folders needs a Mac with Apple silicon." >&2; exit 1
fi

# /Applications if we may write there, otherwise the Applications folder in your home folder.
DEST="/Applications"
if [[ ! -w "$DEST" ]]; then DEST="$HOME/Applications"; mkdir -p "$DEST"; fi
APP="$DEST/$NAME"

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

echo "Downloading Dock Folders…"
curl -fsSL "https://github.com/$REPO/releases/latest/download/DockFolders.zip" -o "$tmp/DockFolders.zip"
ditto -x -k "$tmp/DockFolders.zip" "$tmp"
if [[ ! -d "$tmp/$NAME" ]] || ! codesign --verify --deep "$tmp/$NAME" 2>/dev/null; then
    echo "The download looks damaged. Please try again." >&2; exit 1
fi

echo "Installing to $DEST…"
pkill -f "$APP/Contents/MacOS/DockFolders" 2>/dev/null || true      # the app's own window, if open
rm -rf "$APP"
ditto "$tmp/$NAME" "$APP"

# Folders you already made get the new version too. The Dock keeps each folder's tile drawing
# code in a helper of its own; restart those helpers so they load the new one.
"$APP/Contents/MacOS/DockFolders" --refresh >/dev/null 2>&1 || true
for pid in $(pgrep -f "com.apple.dock.external.extra" || true); do
    if lsof -p "$pid" 2>/dev/null | grep -q "FolderTile.docktileplugin"; then kill -KILL "$pid" 2>/dev/null || true; fi
done

open "$APP"
echo "Done. Click “New Folder…” in the Dock Folders window to make your first folder."
