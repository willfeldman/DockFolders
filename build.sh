#!/bin/bash
# Builds "Dock Folders.app" into ./build.
#   ./build.sh            build only
#   ./build.sh install    build, copy to /Applications, and update existing folders
#   ./build.sh release    build, and zip the app to build/DockFolders.zip for a GitHub release
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Dock Folders.app"
PLUGIN="$APP/Contents/PlugIns/FolderTile.docktileplugin"

swift build -c release
BIN="$(swift build -c release --show-bin-path)/DockFolders"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$PLUGIN/Contents/MacOS"
cp "$BIN" "$APP/Contents/MacOS/DockFolders"

# The Dock tile plug-in: plain Objective-C, so the Dock's helper loads no Swift runtime for it.
clang -bundle -fobjc-arc -O2 -mmacosx-version-min=26.0 -framework AppKit \
    -o "$PLUGIN/Contents/MacOS/FolderTile" Plugin/FolderTile.m

cat > "$PLUGIN/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>local.dockfolders.tile</string>
    <key>CFBundleName</key><string>FolderTile</string>
    <key>CFBundleExecutable</key><string>FolderTile</string>
    <key>CFBundlePackageType</key><string>BNDL</string>
    <key>CFBundleShortVersionString</key><string>1.0.1</string>
    <key>CFBundleVersion</key><string>2</string>
</dict></plist>
EOF

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>CFBundleIdentifier</key><string>local.dockfolders</string>
    <key>CFBundleName</key><string>Dock Folders</string>
    <key>CFBundleDisplayName</key><string>Dock Folders</string>
    <key>CFBundleExecutable</key><string>DockFolders</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0.1</string>
    <key>CFBundleVersion</key><string>2</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>27.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
EOF

"$APP/Contents/MacOS/DockFolders" --make-app-icon "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$PLUGIN"
codesign --force --sign - "$APP"
echo "Built $APP"

if [[ "${1:-}" == "install" ]]; then
    rm -rf "/Applications/Dock Folders.app"
    cp -R "$APP" "/Applications/Dock Folders.app"
    "/Applications/Dock Folders.app/Contents/MacOS/DockFolders" --refresh
    # The Dock keeps each folder's tile plug-in loaded in a helper process of its own. Stop those
    # helpers so the Dock starts them again with the plug-in just built.
    for pid in $(pgrep -f "com.apple.dock.external.extra" || true); do
        if lsof -p "$pid" 2>/dev/null | grep -q "FolderTile.docktileplugin"; then kill -KILL "$pid" || true; fi
    done
    echo "Installed to /Applications/Dock Folders.app"
fi

if [[ "${1:-}" == "release" ]]; then
    rm -f build/DockFolders.zip
    ditto -c -k --keepParent "$APP" build/DockFolders.zip
    echo "Zipped build/DockFolders.zip"
fi
