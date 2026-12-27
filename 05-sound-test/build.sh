#!/bin/zsh
# Builds "Halation Sound Test.app" next to this file. Rebuilding may make macOS ask for sound access again.
set -e; cd "${0:a:h}"; A="Halation Sound Test.app"; rm -rf "$A"; mkdir -p "$A/Contents/MacOS"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos26.0 Analyzer.swift SpotifyTap.swift App.swift -o "$A/Contents/MacOS/SoundTest"
cat > "$A/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>local.halation.soundtest</string><key>CFBundleName</key><string>Halation Sound Test</string><key>CFBundleExecutable</key><string>SoundTest</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>1.0</string><key>LSMinimumSystemVersion</key><string>26.0</string><key>NSHighResolutionCapable</key><true/>
<key>NSAudioCaptureUsageDescription</key><string>Listens to Spotify so the light can follow the beat. Sound is never saved or sent anywhere.</string></dict></plist>
P
xattr -cr "$A"; codesign --force --sign - --identifier local.halation.soundtest "$A"; codesign --verify --strict "$A" && echo "built"
