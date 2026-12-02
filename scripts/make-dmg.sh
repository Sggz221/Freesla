#!/bin/bash
# Uso: ./scripts/make-dmg.sh [ruta/a/Freesla.app]
# Crea build/Freesla-<versión>.dmg con el fondo generado por scripts/make-dmg-background.swift.
# Sin argumentos compila la app en Release. Usa create-dmg (brew install create-dmg); necesita Finder, así que la terminal
# debe tener permiso de Automatización (no sirve en CI sin sesión gráfica).
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${1:-}"
if [ -z "$APP" ]; then
  # ".noindex": Spotlight no indexa la carpeta, así que esta copia de la app no sale al buscar "Freesla".
  xcodebuild -scheme Freesla -configuration Release -derivedDataPath build/DerivedData.noindex -quiet build
  APP="build/DerivedData.noindex/Build/Products/Release/Freesla.app"
fi
[ -d "$APP" ] || { echo "No existe $APP" >&2; exit 1; }

VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$APP/Contents/Info.plist")
OUT="build/Freesla-$VERSION.dmg"

mkdir -p build
command -v create-dmg >/dev/null || { echo "Falta create-dmg: brew install create-dmg" >&2; exit 1; }

STAGE=$(mktemp -d)
trap 'rm -rf "$STAGE"' EXIT
swiftc -O scripts/make-dmg-background.swift -o "$STAGE/mkbg"
"$STAGE/mkbg" "$STAGE/background.png"

# create-dmg copia el contenido de una carpeta; el .app va con su nombre estándar.
mkdir "$STAGE/src"
cp -R "$APP" "$STAGE/src/Freesla.app"
rm -f "$OUT"
# Usa Finder (AppleScript) para colocar iconos y fondo: la primera vez macOS pide permiso
# de Automatización para la terminal. Iconos centrados en (180,175) y (480,175), como la flecha del fondo.
create-dmg \
  --volname "Freesla $VERSION" \
  --volicon "$APP/Contents/Resources/AppIcon.icns" \
  --background "$STAGE/background.png" \
  --window-pos 200 120 --window-size 660 400 \
  --icon-size 112 --text-size 13 \
  --icon Freesla.app 180 175 --hide-extension Freesla.app \
  --app-drop-link 480 175 \
  "$OUT" "$STAGE/src"

echo "Listo: $OUT"
