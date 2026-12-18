# Run by dmgbuild. Only the stapled app and an /Applications link go in the window.
from pathlib import Path

folder = Path(defines["folder"])
app = folder / "FlowVoice.app"
format = "UDZO"
compression_level = 9
files = [str(app)]
symlinks = {"Applications": "/Applications"}
# Avoid Finder flags on the signed app. These invalidate strict code validation.
icon = str(app / "Contents/Resources/AppIcon.icns")
background = str(folder / "Install.png")
window_rect = ((240, 140), (660, 410))
icon_size = 106
text_size = 14
icon_locations = {"FlowVoice.app": (180, 208), "Applications": (480, 208)}
