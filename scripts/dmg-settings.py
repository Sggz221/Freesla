# Ajustes de dmgbuild para el instalador (los usa scripts/make-dmg.sh con -D app=... -D background=...).
# Los iconos van centrados en (180,175) y (480,175): coincide con la flecha de scripts/make-dmg-background.swift.
import os

app = defines["app"]  # noqa: F821  (dmgbuild inyecta `defines`)
background = defines["background"]  # noqa: F821

format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
background = background
window_rect = ((200, 120), (660, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 112
text_size = 13
icon_locations = {
    os.path.basename(app): (180, 175),
    "Applications": (480, 175),
}
hide_extensions = [os.path.basename(app)]
