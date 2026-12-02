#!/bin/bash
#
# Añade una versión a appcast.xml, el feed que leen las instalaciones de Freesla para actualizarse (Sparkle).
#
#   ./scripts/make-appcast.sh <versión> [notas.md]
#
# - Necesita build/Freesla-<versión>.dmg (./scripts/make-dmg.sh) y la clave privada EdDSA de Sparkle en el Llavero
#   (la crea una vez `generate_keys`; sin ella no se puede firmar y las instalaciones rechazarían la actualización).
# - El .dmg se descarga de la release de GitHub de esa versión (v<versión>): hay que subirlo ahí con ese mismo nombre.
# - Las notas (Markdown) se incluyen en el aviso de actualización.
# - Deja appcast.xml en la raíz del repo: hay que hacer commit y push a main (la app lo lee de ahí).
set -euo pipefail

version="${1:?Uso: $0 <versión> [notas.md]}"
notes="${2:-}"
cd "$(dirname "$0")/.."

dmg="build/Freesla-$version.dmg"
[ -f "$dmg" ] || { echo "No existe $dmg: ejecuta antes ./scripts/make-dmg.sh" >&2; exit 1; }

# La herramienta viene con el paquete de Sparkle que descarga Xcode.
tool=$(find "$HOME/Library/Developer/Xcode/DerivedData" -path '*/artifacts/sparkle/Sparkle/bin/generate_appcast' -print -quit 2>/dev/null || true)
[ -n "$tool" ] || { echo "No encuentro generate_appcast: abre el proyecto en Xcode para que descargue Sparkle" >&2; exit 1; }

# generate_appcast trabaja sobre una carpeta: el .dmg nuevo, sus notas y el appcast actual (cuyas entradas conserva).
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cp "$dmg" "$work/"
if [ -f appcast.xml ]; then cp appcast.xml "$work/"; fi
if [ -n "$notes" ]; then cp "$notes" "$work/Freesla-$version.md"; fi

"$tool" "$work" \
  --download-url-prefix "https://github.com/Sggz221/Freesla/releases/download/v$version/" \
  --embed-release-notes \
  --maximum-deltas 0

cp "$work/appcast.xml" appcast.xml
echo "Listo: appcast.xml (haz commit y push a main)"
