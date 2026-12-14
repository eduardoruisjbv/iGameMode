#!/bin/zsh
set -eu
export MACOSX_DEPLOYMENT_TARGET=26.0
cd "$(dirname "$0")"
stage=$(mktemp -d)
trap 'rm -rf "$stage"' EXIT
app="$stage/iGameMode.app"
d="$app/Contents/MacOS"
mkdir -p "$d"
swiftc -target arm64-apple-macosx26.0 Tuning.swift Pacing.swift Policy.swift Boost.swift Tests/main.swift -o "$stage/tests"
"$stage/tests"
cat > "$app/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleShortVersionString</key><string>0.3.0</string>
<key>CFBundleVersion</key><string>3</string>
<key>LSMinimumSystemVersion</key><string>26.0</string>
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
xcrun actool "$PWD/Game.icon" --compile "$app/Contents/Resources" --app-icon Game --platform macosx --minimum-deployment-target 26.0 --output-partial-info-plist "$stage/icons.plist"
swiftc -target arm64-apple-macosx26.0 -O -parse-as-library Worker.swift -o "$d/PolicyWorker"
swiftc -target arm64-apple-macosx26.0 -O -parse-as-library Boost.swift Service.swift -o "$d/GameService"
mkdir -p "$app/Contents/Library/LaunchDaemons"
cat > "$app/Contents/Library/LaunchDaemons/io.github.eduardoruisjbv.iGameMode.service.plist" <<'DAEMON'
<plist version="1.0"><dict>
<key>Label</key><string>io.github.eduardoruisjbv.iGameMode.service</string>
<key>BundleProgram</key><string>Contents/MacOS/GameService</string>
<key>ProgramArguments</key><array><string>GameService</string></array>
<key>AssociatedBundleIdentifiers</key><array><string>io.github.eduardoruisjbv.iGameMode</string></array>
<key>RunAtLoad</key><true/>
<key>KeepAlive</key><true/>
</dict></plist>
DAEMON
plutil -lint -s "$app/Contents/Library/LaunchDaemons/io.github.eduardoruisjbv.iGameMode.service.plist"
swiftc -target arm64-apple-macosx26.0 -O Tuning.swift Pacing.swift Policy.swift Login.swift Boost.swift Play.swift App.swift -o "$d/iGameMode"
codesign --force --deep -s - "$app"
codesign --verify --strict --deep "$app"
ditto "$app" "iGameMode.app"
xattr -cr "iGameMode.app"
