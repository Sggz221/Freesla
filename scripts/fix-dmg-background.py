# Uso: fix-dmg-background.py <punto de montaje> <nombre del fondo>
# dmgbuild guarda en .DS_Store la referencia al fondo ANTES de encoger el volumen, así que el tamaño y la fecha del
# volumen que lleva dentro ya no coinciden con el DMG final y Finder (macOS 26) la ignora. Se regenera sobre el volumen montado.
import sys
from ds_store import DSStore
from mac_alias import Alias, Bookmark

mount, bg = sys.argv[1], sys.argv[2]
path = f"{mount}/{bg}"
with DSStore.open(f"{mount}/.DS_Store", "r+") as d:
    icvp = dict(d["."]["icvp"].value if hasattr(d["."]["icvp"], "value") else d["."]["icvp"])
    icvp["backgroundImageAlias"] = Alias.for_file(path).to_bytes()
    d["."]["icvp"] = icvp
    d["."]["pBBk"] = Bookmark.for_file(path)
