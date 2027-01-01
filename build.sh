#!/bin/bash
# Builds, tests and packages build/Pulpo.app
#   ARCHS="arm64 x86_64"                 for Apple silicon and Intel, otherwise only for this Mac
#   VERSION=0.2                          otherwise the last released one
#   SIGN="Developer ID Application: …"   to sign for other Macs, otherwise only for this Mac
set -euo pipefail
cd "$(dirname "$0")"
app=build/Pulpo.app
version=${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null || echo 0)}
version=${version#v}
rm -rf "$app" build/icon.iconset build/Pulpo-*
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/icon.iconset
for arch in ${ARCHS:-$(uname -m)}; do
  swiftc -O -wmo -target "$arch-apple-macos14.0" Sources/*.swift -o "build/Pulpo-$arch" &
done
for job in $(jobs -p); do wait "$job"; done
lipo -create build/Pulpo-* -output "$app/Contents/MacOS/Pulpo"
rm build/Pulpo-*
"$app/Contents/MacOS/Pulpo" --self-test
"$app/Contents/MacOS/Pulpo" --icon build/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon.png --out build/icon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s * 2)) $((s * 2)) build/icon.png --out build/icon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
cp LICENSE.md "$app/Contents/Resources/"
iconutil -c icns build/icon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.antim8.pulpo</string>
  <key>CFBundleName</key><string>Pulpo</string>
  <key>CFBundleExecutable</key><string>Pulpo</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
if [ -n "${SIGN:-}" ]; then
  codesign --force --options runtime --timestamp --sign "$SIGN" "$app"
else
  codesign --force --sign - "$app"
fi
echo "Built $app"
