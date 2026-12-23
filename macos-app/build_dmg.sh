#!/usr/bin/env bash
set -euo pipefail

# Compila OpenUltronMac.app y empaqueta OpenUltron-Mac.dmg instalable en 1 paso.
# Usa Xcode (xcodebuild) si está instalado; si la Mac solo tiene las Command Line
# Tools, compila con swiftc y arma el bundle .app a mano (mismo resultado).
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$SCRIPT_DIR/OpenUltronMac"
PROJECT_PATH="$PROJECT_DIR/OpenUltronMac.xcodeproj"
STAGE_DIR="$SCRIPT_DIR/dmg-stage"
DERIVED_DIR="$SCRIPT_DIR/xcode-derived"
CLT_OUT_DIR="$SCRIPT_DIR/clt-build"
DMG_OUT="$SCRIPT_DIR/OpenUltron-Mac.dmg"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: build_dmg.sh debe ejecutarse en una Mac."
  exit 1
fi

# Nunca borrar salidas previas: respaldarlas con fecha y hora.
backup_if_exists() {
  if [[ -e "$1" ]]; then
    mv "$1" "$1.backup-$(date +%Y%m%d-%H%M%S)"
  fi
}

USE_XCODE=0
if xcodebuild -version >/dev/null 2>&1; then
  USE_XCODE=1
fi

if [[ $USE_XCODE -eq 1 ]]; then
  echo "==> Compilando OpenUltronMac.app con Xcode (Release, Apple Silicon arm64)..."
  backup_if_exists "$DERIVED_DIR"
  xcodebuild \
    -project "$PROJECT_PATH" \
    -target OpenUltronMac \
    -configuration Release \
    -derivedDataPath "$DERIVED_DIR" \
    ARCHS=arm64 \
    CODE_SIGN_IDENTITY="-" \
    CODE_SIGNING_REQUIRED=NO \
    build
  APP_PATH="$DERIVED_DIR/Build/Products/Release/OpenUltronMac.app"
else
  echo "==> Xcode no está instalado; compilando OpenUltronMac.app con swiftc (Command Line Tools, arm64, Release)..."
  command -v swiftc >/dev/null 2>&1 || { echo "Error: no hay swiftc. Instala las Command Line Tools: xcode-select --install"; exit 1; }
  backup_if_exists "$CLT_OUT_DIR"
  APP_PATH="$CLT_OUT_DIR/OpenUltronMac.app"
  mkdir -p "$APP_PATH/Contents/MacOS" "$APP_PATH/Contents/Resources" "$CLT_OUT_DIR/obj"

  SDK="$(xcrun --show-sdk-path)"
  swiftc -O -swift-version 5 -parse-as-library \
    -target arm64-apple-macos14.0 -sdk "$SDK" \
    -module-name OpenUltronMac \
    -framework SwiftUI -framework AppKit -framework AVFoundation \
    -framework Speech -framework ApplicationServices -framework CoreGraphics \
    -o "$APP_PATH/Contents/MacOS/OpenUltronMac" \
    "$PROJECT_DIR"/Sources/*.swift

  # Info.plist con las variables de Xcode resueltas.
  sed -e 's/\$(EXECUTABLE_NAME)/OpenUltronMac/g' \
      -e 's/\$(PRODUCT_BUNDLE_IDENTIFIER)/com.koriano1980.openultron.mac/g' \
      "$PROJECT_DIR/Resources/Info.plist" > "$APP_PATH/Contents/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP_PATH/Contents/Info.plist" >/dev/null 2>&1 || true
  printf 'APPL????' > "$APP_PATH/Contents/PkgInfo"

  # Ícono: actool compila el catálogo; si no puede, se genera AppIcon.icns con iconutil.
  ASSETS="$PROJECT_DIR/Assets.xcassets"
  if ! xcrun actool "$ASSETS" --compile "$APP_PATH/Contents/Resources" \
        --platform macosx --minimum-deployment-target 14.0 --app-icon AppIcon \
        --output-partial-info-plist "$CLT_OUT_DIR/obj/assetcatalog_generated_info.plist" \
        > "$CLT_OUT_DIR/obj/actool.log" 2>&1; then
    echo "    actool no disponible; generando AppIcon.icns con iconutil..."
    ICONSET="$CLT_OUT_DIR/obj/AppIcon.iconset"
    mkdir -p "$ICONSET"
    cp "$ASSETS/AppIcon.appiconset/"*.png "$ICONSET/"
    iconutil -c icns "$ICONSET" -o "$APP_PATH/Contents/Resources/AppIcon.icns"
  fi

  codesign --force --deep --sign - "$APP_PATH"
fi

if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: no se encontró $APP_PATH tras compilar."
  exit 1
fi
codesign --verify --deep --strict "$APP_PATH" && echo "==> Firma ad-hoc verificada."
lipo -info "$APP_PATH/Contents/MacOS/OpenUltronMac"

echo "==> Preparando instalador DMG..."
backup_if_exists "$DMG_OUT"
backup_if_exists "$STAGE_DIR"
mkdir -p "$STAGE_DIR"
ditto "$APP_PATH" "$STAGE_DIR/OpenUltronMac.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
  -volname "OpenUltron Mac" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_OUT"

mv "$STAGE_DIR" "$STAGE_DIR.done-$(date +%Y%m%d-%H%M%S)"
hdiutil verify "$DMG_OUT"
echo "✅ Instalador generado: $DMG_OUT"
echo "   Puedes copiar este .dmg directamente a tu MacBook Pro M4 y arrastrar OpenUltronMac.app a Aplicaciones."
