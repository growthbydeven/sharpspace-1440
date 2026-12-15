#!/bin/zsh
# Builds SharpSpace1440.app (universal: Apple Silicon + Intel) and
# SharpSpace1440-<version>.dmg next to this script.
# Used by GitHub Actions for releases; also works locally on a Mac.
set -e
cd "$(dirname "$0")"

VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
APP="SharpSpace1440.app"
DMG="SharpSpace1440-${VERSION}.dmg"

rm -rf "$APP" "$DMG" dmg-staging .build-arch
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" .build-arch
cp Info.plist "$APP/Contents/Info.plist"

for ARCH in arm64 x86_64; do
  echo "Building ${ARCH}…"
  xcrun swiftc -O -parse-as-library \
    -target "${ARCH}-apple-macos14.0" \
    -import-objc-header Sources/CGVirtualDisplayPrivate.h \
    -framework AppKit -framework SwiftUI -framework CoreGraphics -framework ServiceManagement \
    -o ".build-arch/SharpSpace1440-${ARCH}" \
    Sources/main.swift
done
lipo -create .build-arch/SharpSpace1440-arm64 .build-arch/SharpSpace1440-x86_64 \
  -output "$APP/Contents/MacOS/SharpSpace1440"
rm -rf .build-arch

# App icon (optional: never fail the build over it)
if xcrun swift Sources/make-icon.swift >/dev/null 2>&1 && \
   iconutil -c icns AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns" 2>/dev/null; then
  echo "Icon added."
fi
rm -rf AppIcon.iconset

# Ad-hoc sign (no Developer ID / notarisation: first launch needs
# right-click > Open, documented in the README).
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"

mkdir -p dmg-staging
cp -R "$APP" dmg-staging/
ln -s /Applications dmg-staging/Applications
hdiutil create -volname "SharpSpace 1440" -srcfolder dmg-staging \
  -ov -format UDZO "$DMG"
rm -rf dmg-staging

echo "Built: $DMG"
ls -lh "$DMG"
shasum -a 256 "$DMG"
