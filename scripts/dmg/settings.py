# The window people see when they open the download. scripts/release.sh runs it through dmgbuild.
# Icon positions are the icons' centres and line up with background.html.
import os

root = os.environ["WHIPPET_ROOT"]
app = os.environ["WHIPPET_APP"]

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")
background = os.path.join(root, "scripts/dmg/background.tiff")

# Finder's title bar (22 to 32 points) comes on top of the 420 points of artwork.
window_rect = ((240, 160), (660, 448))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 128
text_size = 14
arrange_by = None
icon_locations = {"Whippet.app": (165, 236), "Applications": (495, 236)}
