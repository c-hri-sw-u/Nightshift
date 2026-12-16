# The DMG window, for dmgbuild (https://github.com/dmgbuild/dmgbuild), which scripts/release.sh runs:
#   dmgbuild -s scripts/dmg-settings.py -D app=.build/Nightshift.app -D background=bg.tiff "Nightshift" out.dmg
# The background is drawn by scripts/make-icon.swift (dmg); the icon positions here match its arrow.
import os.path

app = defines["app"]
format = "UDZO"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")   # The mounted volume's icon
background = defines["background"]
window_rect = ((200, 120), (640, 400))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 128
text_size = 13
icon_locations = {os.path.basename(app): (170, 210), "Applications": (470, 210)}
