#!/usr/bin/env bash
# Builds the trial of the Mac layer, and the helper app it works on, in build/. Needs a Mac.
set -euo pipefail
cd "$(dirname -- "$0")/.."
export PATH="$HOME/.blood/bin:$PATH"
mkdir -p build
blood build mac.guard.main -o build/contexts-blood-guard
blood build mac.trial.main -o build/trial
helper="build/Trial Helper.app/Contents"
rm -rf "build/Trial Helper.app"
mkdir -p "$helper/MacOS"
cp build/trial build/contexts-blood-guard "$helper/MacOS/"
cat > "$helper/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>trial</string>
<key>CFBundleIdentifier</key><string>local.contexts-blood.trial-helper</string>
<key>CFBundleName</key><string>Trial Helper</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - "$helper/MacOS/contexts-blood-guard"
codesign --force --sign - "build/Trial Helper.app"
