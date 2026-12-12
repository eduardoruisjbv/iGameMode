#!/bin/zsh
set -eu
cd "$(dirname "$0")"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/iGameMode.app"
d="$app/Contents/MacOS"
mkdir -p "$d"
swiftc Tuning.swift Pacing.swift Policy.swift Tests/main.swift -o "$stage/tests"
"$stage/tests"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.eduardoruisjbv.iGameMode</string>
<key>CFBundleName</key><string>iGameMode</string>
<key>CFBundleExecutable</key><string>iGameMode</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconName</key><string>Game</string>
<key>CFBundleIconFile</key><string>Game</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
mkdir -p "$app/Contents/Resources"
xcrun actool Game.icon --compile "$app/Contents/Resources" --app-icon Game --platform macosx --minimum-deployment-target 26.0 --output-partial-info-plist "$stage/icons.plist"
swiftc -O -parse-as-library Worker.swift -o "$d/PolicyWorker"
swiftc -O Tuning.swift Pacing.swift Policy.swift Login.swift App.swift -o "$d/iGameMode"
codesign --force --deep -s - "$app"
codesign --verify --strict --deep "$app"
ditto "$app" "iGameMode.app"
xattr -cr "iGameMode.app"
