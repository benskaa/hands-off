# Settings for dmgbuild: how the window of the disk image looks. Used by make.sh.
# The icon places are the same as in picture.swift, so change both together.
app = defines["app"]

format = "ULFO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
icon = defines["icon"]
background = defines["picture"]

# 660 x 440 points under a 28 point title bar. The picture is 20 points taller, so another title bar leaves no gap.
window_rect = ((260, 180), (660, 468))
default_view = "icon-view"
show_icon_preview = False
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False

icon_size = 112
text_size = 12
arrange_by = None
# No hide_extensions: it puts a Finder flag on the app, and then the signature is no longer valid.
icon_locations = {"Hands Off.app": (165, 258), "Applications": (495, 258)}
