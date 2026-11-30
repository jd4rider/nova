#!/usr/bin/env bash
# Build NovaCraft and install it as /Applications/NovaCraft.app.
#
# The game binary is compiled by the self-hosted Nova compiler. No Rust, Cargo
# or other language runtime is involved in building or running the game.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
nova_root="$(cd "$here/../.." && pwd)"
nova_tool="${NOVA_TOOL:-$nova_root/examples/nova-tool/target/nova/nova-tool}"
app_name="NovaCraft"
bundle="$here/dist/$app_name.app"
install_to="${NOVACRAFT_INSTALL_PATH:-/Applications/$app_name.app}"
version="$(cat "$here/VERSION" 2>/dev/null || echo 0.1.0)"

if [ ! -x "$nova_tool" ]; then
  echo "install-macos: Nova compiler not found at $nova_tool" >&2
  echo "install-macos: build it with: make -C $nova_root/examples/nova-tool nova" >&2
  exit 1
fi

echo "==> atlas"
(cd "$here/tools/atlas" && "$nova_tool" build >/dev/null)
(cd "$here" && ./tools/atlas/target/nova/novacraft-atlas >/dev/null)

echo "==> models"
(cd "$here/tools/model" && "$nova_tool" build >/dev/null)
(cd "$here" && ./tools/model/target/nova/novacraft-model)

echo "==> game"
(cd "$here" && "$nova_tool" build >/dev/null)

echo "==> bundle"
rm -rf "$bundle"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$here/target/nova/novacraft" "$bundle/Contents/MacOS/$app_name"
cp "$here/assets/blocks.png" "$bundle/Contents/Resources/blocks.png"
cp "$here"/assets/models/*.novamesh "$bundle/Contents/Resources/"

if [ -f "$here/assets/icon.png" ]; then
  iconset="$here/dist/$app_name.iconset"
  rm -rf "$iconset"
  mkdir -p "$iconset"
  for size in 16 32 64 128 256 512; do
    sips -z "$size" "$size" "$here/assets/icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$here/assets/icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
  done
  iconutil -c icns "$iconset" -o "$bundle/Contents/Resources/$app_name.icns"
  rm -rf "$iconset"
fi

cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$app_name</string>
  <key>CFBundleDisplayName</key><string>$app_name</string>
  <key>CFBundleExecutable</key><string>$app_name</string>
  <key>CFBundleIdentifier</key><string>dev.nova.novacraft</string>
  <key>CFBundleIconFile</key><string>$app_name</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>NovaCraft, built on Nova Engine</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$bundle" >/dev/null 2>&1 || echo "install-macos: ad-hoc codesign skipped"

echo "==> install"
rm -rf "$install_to"
cp -R "$bundle" "$install_to"
# A fresh bundle must not inherit the quarantine bit from any copy.
xattr -dr com.apple.quarantine "$install_to" 2>/dev/null || true

echo "installed $install_to ($version)"
