name: Release DMG

# Builds the app on a macOS 26 runner (Liquid Glass SDK) and publishes
# a DMG to GitHub Releases, so anyone can install without building.
on:
  push:
    branches: [main]
    paths:
      - "Sources/**"
      - "Info.plist"
      - "build-dmg.sh"
      - ".github/workflows/release.yml"
  workflow_dispatch:

permissions:
  contents: write

jobs:
  release:
    runs-on: macos-26
    steps:
      - uses: actions/checkout@v5

      - name: Build universal app + DMG
        run: zsh build-dmg.sh

      - name: Publish DMG to GitHub Releases
        env:
          GH_TOKEN: ${{ github.token }}
        run: |
          VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Info.plist)
          TAG="v${VERSION}"
          DMG="SharpSpace1440-${VERSION}.dmg"
          NOTES="Download **${DMG}**, open it, drag **SharpSpace1440** into **Applications**.

          First launch only: right-click the app and choose **Open** (ad-hoc signed, not notarised), then pick a workspace from the menu-bar display icon.

          macOS 14+ · Apple Silicon + Intel · Liquid Glass UI on macOS 26+."
          if gh release view "$TAG" >/dev/null 2>&1; then
            gh release upload "$TAG" "$DMG" --clobber
          else
            gh release create "$TAG" "$DMG" \
              --title "SharpSpace 1440 ${TAG}" \
              --notes "$NOTES"
          fi
          echo "Release: $(gh release view "$TAG" --json url --jq .url)"
