# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow"]
# ///
"""Vedivox icon: a hare on a red disc, half behind the horizon.

Writes every PNG AppIcon.appiconset lists, the hare of the empty meeting list, the site's icons
and the README header (the icon beside the word «vedivox», dark and light):

    brew install librsvg    # once: rsvg-convert, the icon has a grain filter and blend modes
    uv run scripts/app_icon.py

The drawings are three SVG files next to this script, on the 1024 canvas of the macOS icon grid:
`app_icon.svg` for 64 px and up, `app_icon_small.svg`, with larger features and no grain, for the
16 and 32 px files and the browser tab. Files of 32 px and less have no shadow, and the plate of the
small drawing has its edges on their pixel grid. `app_icon_quiet.svg` is the hare with its ears
down, for the empty meeting list.

The menu bar draws its own hare in Swift, `MenuBarGlyph.swift`.
"""

import io
import math
import pathlib
import re
import subprocess

from PIL import Image, ImageDraw, ImageFilter


ROOT = pathlib.Path(__file__).resolve().parent.parent
ASSETS = ROOT / "Vedivox/Vedivox/Assets.xcassets"
ICONS = ASSETS / "AppIcon.appiconset"
IMAGES = ROOT / "docs/images"
SITE = ROOT / "site/assets"
BIG = (ROOT / "scripts/app_icon.svg").read_text()
SMALL = (ROOT / "scripts/app_icon_small.svg").read_text()
QUIET = (ROOT / "scripts/app_icon_quiet.svg").read_text()
# (file, pixels): what AppIcon.appiconset/Contents.json lists.
FILES = (
    ("icon_16.png", 16),
    ("icon_16@2x.png", 32),
    ("icon_32.png", 32),
    *((f"icon_{n}.png", n) for n in (64, 128, 256, 512, 1024)),
)
SMALL_UP_TO = 32
QUIET_PT = 128

# The plate of the big drawing on the canvas, for its shadow: x0, y0, x1, y1, radius.
PLATE = (100, 100, 924, 924, 186)


def swap(svg: str, pattern: str, new: str) -> str:
    svg, found = re.subn(pattern, new, svg, count=1)
    assert found, f"no {pattern} in the drawing"
    return svg


def raster(svg: str, px: int) -> Image.Image:
    png = subprocess.run(
        ["rsvg-convert", "-w", str(px), "-h", str(px)], input=svg.encode(), stdout=subprocess.PIPE, check=True
    ).stdout
    return Image.open(io.BytesIO(png)).convert("RGBA")


def render(size: int) -> Image.Image:
    if size <= SMALL_UP_TO:
        # Averaged down from the full canvas: every pixel is its true coverage.
        return raster(SMALL, 1024).reduce(1024 // size)
    side = size * 4
    k = side / 1024
    x0, y0, x1, y1, radius = PLATE
    shadow = Image.new("RGBA", (side, side), (0, 0, 0, 0))
    box = [v * k for v in (x0, y0 + 12, x1, y1 + 12)]
    ImageDraw.Draw(shadow).rounded_rectangle(box, radius * k, fill=(0, 0, 0, 90))
    canvas = shadow.filter(ImageFilter.GaussianBlur(14 * k))
    canvas.alpha_composite(raster(BIG, side))
    return canvas.resize((size, size), Image.Resampling.LANCZOS)


def plate(svg: str, size: int) -> Image.Image:
    """The plate alone, without the margins of the macOS grid and the shadow."""
    cropped = swap(svg, r'viewBox="[^"]*"', 'viewBox="0 0 824 824"')
    return raster(cropped, size * 4).resize((size, size), Image.Resampling.LANCZOS)


def touch_icon() -> Image.Image:
    """Square and opaque: iOS rounds the corners itself and paints clear ones black."""
    return plate(swap(BIG, ' rx="186"', ""), 180).convert("RGB")


# ── The word ───────────────────────────────────────────────────────────────────────────
PAPER = "#f4f3e0"  # oklch(0.96 0.025 103), text on a dark page
FG_LIGHT = "#181b20"  # text on a light page
REC = "#f84b4b"  # oklch(0.66 0.21 25)

# Lowercase «vedivox» in one stroke of 22 units, x-height 100 with the baseline at 100 and the
# x-line at 0. The dot of i is red.
WORD_W = 22
V_RUN = 38.32
I_DOT_R = 14.667
I_DOT_GAP = 6.515


def n(x: float) -> str:
    return f"{x:.1f}".rstrip("0").rstrip(".")


def path(d: str, c: str) -> str:
    return f'<path d="{d}" fill="none" stroke="{c}" stroke-width="{WORD_W}" stroke-linecap="round" stroke-linejoin="round"/>'


def ring(cx: float, c: str) -> str:
    return f'<circle cx="{n(cx)}" cy="50" r="39" fill="none" stroke="{c}" stroke-width="{WORD_W}"/>'


def letter(ch: str, x: float, c: str) -> tuple[float, str]:
    """(advance, svg) of a letter whose left ink edge is at x."""
    match ch:
        case "v":
            return 2 * V_RUN + 22, path(f"M{n(x + 11)} 11L{n(x + 11 + V_RUN)} 89L{n(x + 11 + 2 * V_RUN)} 11", c)
        case "e":
            end = f"{n(x + 50 + 39 * math.cos(0.72))} {n(50 + 39 * math.sin(0.72))}"
            return 100, path(f"M{n(x + 11)} 50H{n(x + 89)}A39 39 0 1 0 {end}", c)
        case "d":
            return 100, ring(x + 50, c) + path(f"M{n(x + 89)} -39V89", c)
        case "i":
            stem = path(f"M{n(x + 11)} 11V89", c)
            return 22, stem + f'<circle cx="{n(x + 11)}" cy="{n(-I_DOT_GAP - I_DOT_R)}" r="{n(I_DOT_R)}" fill="{REC}"/>'
        case "o":
            return 100, ring(x + 50, c)
        case "x":
            return 86, path(f"M{n(x + 11)} 11L{n(x + 75)} 89M{n(x + 75)} 11L{n(x + 11)} 89", c)
    raise ValueError(ch)


# Gap before each letter, in word units.
WORD = (("v", 0), ("e", 2), ("d", 13), ("i", 22), ("v", 14), ("o", 2), ("x", 8))


def word_svg(fg: str) -> tuple[float, str]:
    """(right ink edge, svg) of the word."""
    x, word = 0.0, ""
    for ch, gap in WORD:
        x += gap
        advance, svg = letter(ch, x, fg)
        word += svg
        x += advance
    return x, word


def header_svg(fg: str) -> str:
    """The icon (200 units, the big drawing) and the word beside it at half scale."""
    x, word = word_svg(fg)
    width = 212 + x * 0.5 + 6
    icon = swap(BIG, "<svg ", '<svg width="200" height="200" ')
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 {n(width)} 200" role="img" aria-label="Vedivox">\n'
        f"{icon.strip()}\n"
        f'<g transform="translate(212 76) scale(0.5)">{word}</g>\n</svg>\n'
    )


if __name__ == "__main__":
    for name, size in FILES:
        render(size).save(ICONS / name, optimize=True)
    for suffix, scale in (("", 1), ("@2x", 2)):
        plate(QUIET, QUIET_PT * scale).save(ASSETS / f"QuietHare.imageset/quiet_hare{suffix}.png", optimize=True)
    render(32).save(SITE / "favicon-32.png", optimize=True)
    touch_icon().save(SITE / "apple-touch-icon.png", optimize=True)
    # The tab shows the plate without the margins of the macOS grid.
    (SITE / "icon.svg").write_text(swap(SMALL, r'viewBox="[^"]*"', 'viewBox="96 96 832 832"'))
    (IMAGES / "vedivox-header-dark.svg").write_text(header_svg(PAPER))
    (IMAGES / "vedivox-header-light.svg").write_text(header_svg(FG_LIGHT))
