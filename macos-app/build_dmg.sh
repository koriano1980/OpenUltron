#!/usr/bin/env bash
set -euo pipefail

# Compila OpenUltronMac.app y empaqueta OpenUltron-Mac.dmg instalable en 1 paso
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$SCRIPT_DIR/OpenUltronMac"
PROJECT_PATH="$PROJECT_DIR/OpenUltronMac.xcodeproj"
STAGE_DIR="$SCRIPT_DIR/dmg-stage"
DERIVED_DIR="$SCRIPT_DIR/xcode-derived"
DMG_OUT="$SCRIPT_DIR/OpenUltron-Mac.dmg"

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: build_dmg.sh debe ejecutarse en una Mac con Xcode instalado."
  exit 1
fi

echo "==> Compilando OpenUltronMac.app (Release, Apple Silicon arm64)..."
rm -rf "$STAGE_DIR" "$DMG_OUT"
mkdir -p "$STAGE_DIR"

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
if [[ ! -d "$APP_PATH" ]]; then
  echo "Error: no se encontró $APP_PATH tras xcodebuild."
  exit 1
fi

echo "==> Preparando instalador DMG..."
cp -R "$APP_PATH" "$STAGE_DIR/OpenUltronMac.app"
ln -s /Applications "$STAGE_DIR/Applications"

hdiutil create \
  -volname "OpenUltron Mac" \
  -srcfolder "$STAGE_DIR" \
  -ov \
  -format UDZO \
  "$DMG_OUT"

rm -rf "$STAGE_DIR"
echo "✅ Instalador generado: $DMG_OUT"
echo "   Puedes copiar este .dmg directamente a tu MacBook Pro M4 y arrastrar OpenUltronMac.app a Aplicaciones."
