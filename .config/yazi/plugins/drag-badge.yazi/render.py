"""Regenerate badge.rgba with ImageMagick; Yazi needs only the finished strip."""
from pathlib import Path
import subprocess
import sys

font = Path(sys.argv[1]) if len(sys.argv) > 1 else Path.home() / "Library/Fonts/JetBrainsMonoNerdFontPropo-SemiBold.ttf"
output = Path(__file__).with_name("badge.rgba")
args = [
    "magick", "-size", "1568x288", "xc:none",
    "-fill", "#1e1e2e", "-stroke", "#585b70", "-strokewidth", "8",
    "-draw", "roundrectangle 4,4 1563,283 76,76",
    "-stroke", "none", "-fill", "#89b4fa",
    "-draw", "path 'M 116,64 H 183 L 236,117 V 208 Q 236,224 220,224 H 116 Q 100,224 100,208 V 80 Q 100,64 116,64 Z'",
    "-fill", "#1e1e2e", "-draw", "polygon 182,74 182,119 227,119",
    "-draw", "roundrectangle 124,145 212,155 5,5 roundrectangle 124,174 187,184 5,5",
    "-font", str(font), "-pointsize", "120", "-fill", "#cdd6f4",
]
for i, char in enumerate("0123456789 files"):
    if char != " ":
        args.extend(["-draw", f"text {320 + 72*i},187 '{char}'"])
# Avoid ringing along the outline. Kitty 0.51.1 copies both raw and decoded
# PNG thumbnails straight into AppKit's premultiplied NSBitmapImageRep.
strip = bytearray(subprocess.check_output(
    [*args, "-filter", "Triangle", "-resize", "392x72!", "-depth", "8", "rgba:-"]
))
if len(strip) != 392 * 72 * 4:
    raise ValueError("unexpected badge strip dimensions")
for i in range(0, len(strip), 4):
    alpha = strip[i + 3]
    if alpha < 255:
        for channel in range(i, i + 3):
            strip[channel] = (strip[channel] * alpha + 127) // 255
output.write_bytes(strip)

# Keep the common single-file drag small over SSH.
glyphs = "0123456789 files"
pixels = bytearray()
for y in range(72):
    row = strip[y * 392 * 4:(y + 1) * 392 * 4]
    pixels.extend(row[:80 * 4])
    for char in "1 file":
        start = (80 + glyphs.index(char) * 18) * 4
        pixels.extend(row[start:start + 18 * 4])
    pixels.extend(row[-24 * 4:])
subprocess.run(["magick", "-size", "212x72", "-depth", "8", "rgba:-", "-strip",
                "PNG32:" + str(output.with_name("single.png"))], input=pixels, check=True)
