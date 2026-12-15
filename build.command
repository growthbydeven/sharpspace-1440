#!/bin/zsh
# Double-click this file on the MacBook. It builds SharpSpace1440.app
# next to itself (Apple Silicon, macOS 14+, Liquid Glass on macOS 26+), ad-hoc signs it, and opens it.
set -e
cd "$(dirname "$0")"

if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "Swift compiler not found. Installing Command Line Tools…"
  xcode-select --install || true
  echo "Finish that install, then double-click build.command again."
  read -k 1 "?Press any key to close."
  exit 1
fi

APP="SharpSpace1440.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"

echo "Building SharpSpace1440 (arm64)…"
xcrun swiftc -O -parse-as-library \
  -target arm64-apple-macos14.0 \
  -import-objc-header Sources/CGVirtualDisplayPrivate.h \
  -framework AppKit -framework SwiftUI -framework CoreGraphics -framework ServiceManagement \
  -o "$APP/Contents/MacOS/SharpSpace1440" \
  Sources/main.swift

# App icon (optional: never fail the build over it)
if xcrun swift Sources/make-icon.swift >/dev/null 2>&1 && iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  echo "Icon added."
fi
rm -rf AppIcon.iconset

codesign --force --deep --sign - "$APP"
echo "Built: $(pwd)/$APP"
echo "Opening it — look for the display icon in the menu bar (top right)."
open "$APP"
