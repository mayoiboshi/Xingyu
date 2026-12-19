#!/bin/bash
set -eu
app="星屿游戏库.app/Contents"
mkdir -p "$app/MacOS" "$app/Helpers" "$app/Resources"
src="${1:-vendor/electron}"
if [ ! -d "$app/Helpers/Electron.app" ]; then
  if [ ! -x "$src/Electron.app/Contents/MacOS/Electron" ] || [ ! -f "$src/LICENSE" ] || [ ! -f "$src/LICENSES.chromium.html" ]; then
    echo "请提供包含 Electron.app、LICENSE 和 LICENSES.chromium.html 的解压目录。详见 README.md。" >&2
    exit 1
  fi
  cp "$src/LICENSE" "$src/LICENSES.chromium.html" "$app/Resources/"
  ditto "$src/Electron.app" "$app/Helpers/Electron.app"
fi
cat > "$app/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.othergame.islands</string>
<key>CFBundleExecutable</key><string>Islands</string>
<key>CFBundleName</key><string>星屿游戏库</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleIconFile</key><string>Star.icns</string>
<key>CFBundleVersion</key><string>3</string>
</dict></plist>
PLIST
bash icon.sh "$app"
cp Dusk.png Tyrano.cjs Localization.cjs Overlay.cjs 汉化说明.md "$app/Resources/"
swiftc -parse-as-library Library.swift Engines.swift Native/WineProfile.swift -o "$app/MacOS/Islands"
codesign --force --deep --sign - "星屿游戏库.app"
