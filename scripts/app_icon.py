# /// script
# requires-python = ">=3.12"
# dependencies = ["pillow"]
# ///
"""Vedivox icon: a hare on a red disc, half behind the horizon.

Writes every PNG AppIcon.appiconset lists, the site's icons and the README header (the icon
beside the word, dark and light):

    brew install librsvg    # once: rsvg-convert, the icon has a grain filter and blend modes
    uv run scripts/app_icon.py

The drawings are two SVG files next to this script, on the 1024 canvas of the macOS icon grid:
`app_icon.svg` for 64 px and up, `app_icon_small.svg`, with larger features and no grain, for the
16 and 32 px files and the browser tab. Files of 32 px and less have no shadow, and the plate of the
small drawing has its edges on their pixel grid.

The word «vedivox» is drawn from the numbers below. Its first letter in the wordmark is a sign of
its own: a V of two strokes, yellow and the colour of the text, with a red dot under the tip.
"""

import io
import math
import pathlib
import re
import subprocess

from PIL import Image, ImageDraw, ImageFilter


ROOT = pathlib.Path(__file__).resolve().parent.parent
ICONS = ROOT / "Vedivox/Vedivox/Assets.xcassets/AppIcon.appiconset"
IMAGES = ROOT / "docs/images"
SITE = ROOT / "site/assets"
BIG = (ROOT / "scripts/app_icon.svg").read_text()
SMALL = (ROOT / "scripts/app_icon_small.svg").read_text()
# (file, pixels): what AppIcon.appiconset/Contents.json lists.
FILES = (
    ("icon_16.png", 16),
    ("icon_16@2x.png", 32),
    ("icon_32.png", 32),
    *((f"icon_{n}.png", n) for n in (64, 128, 256, 512, 1024)),
)
SMALL_UP_TO = 32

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


def touch_icon() -> Image.Image:
    """The plate alone, square and opaque: iOS rounds the corners itself and paints clear ones black."""
    square = swap(swap(BIG, r'viewBox="[^"]*"', 'viewBox="0 0 824 824"'), ' rx="186"', "")
    return raster(square, 720).resize((180, 180), Image.Resampling.LANCZOS).convert("RGB")


# ── The word ───────────────────────────────────────────────────────────────────────────
YELLOW = "#e2cc47"  # oklch(0.84 0.15 100)
PAPER = "#f4f3e0"  # oklch(0.96 0.025 103), text on a dark page
FG_LIGHT = "#181b20"  # text on a light page
REC = "#f84b4b"  # oklch(0.66 0.21 25)

# The sign, on a 1024 canvas: two strokes from the free end down, the dot.
STROKE_W = 96
LEFT, RIGHT = ((281, 270), (450, 614)), ((743, 270), (574, 614))
DOT, DOT_R = (512, 740), 64

# Lowercase «vedivox» in the stroke of the sign: 22 units, x-height 100 with the baseline
# at 100 and the x-line at 0. v takes the slope of the sign, the dot of i is the dot of the
# sign mirrored upwards: the same radius and the same gap to its stroke, in red.
WORD_W = 22
SCALE = STROKE_W / WORD_W  # sign units per word unit
V_RUN = 78 * (LEFT[1][0] - LEFT[0][0]) / (LEFT[1][1] - LEFT[0][1])
I_DOT_R = DOT_R / SCALE
I_DOT_GAP = (math.hypot(DOT[0] - LEFT[1][0], DOT[1] - LEFT[1][1]) - STROKE_W / 2 - DOT_R) / SCALE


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


def run(letters: tuple[tuple[str, int], ...], x: float, fg: str) -> tuple[float, str]:
    """(right ink edge, svg) of letters set from x."""
    word = ""
    for ch, gap in letters:
        x += gap
        advance, svg = letter(ch, x, fg)
        word += svg
        x += advance
    return x, word


def wordmark_svg(fg: str) -> str:
    """The word with the sign for its first letter (owner, 2026-11-18): the two strokes and the
    dot without the plate, at the stroke of the word, the dot standing on the baseline. «They»
    take the colour of the text; «edivox» sits as close to the right stroke as to a lowercase v."""

    def at(p: tuple[float, float]) -> tuple[float, float]:
        return (p[0] - LEFT[0][0] + STROKE_W / 2) / SCALE, 100 - (DOT[1] + DOT_R - p[1]) / SCALE

    sign = ""
    for stroke, c in ((LEFT, YELLOW), (RIGHT, fg)):
        (ax, ay), (bx, by) = map(at, stroke)
        sign += path(f"M{n(ax)} {n(ay)}L{n(bx)} {n(by)}", c)
    cx, cy = at(DOT)
    sign += f'<circle cx="{n(cx)}" cy="{n(cy)}" r="{n(I_DOT_R)}" fill="{REC}"/>'
    # The right stroke where the arm of a lowercase v ends (y 11), plus half a stroke: the edge the next letter is set from.
    edge = bx + (ax - bx) * (by - 11) / (by - ay) + WORD_W / 2
    width, word = run(WORD[1:], edge, fg)
    return (
        f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="-2 -52 {n(width + 4)} 154" role="img" aria-label="Vedivox">'
        f"{sign}{word}</svg>\n"
    )


def header_svg(fg: str) -> str:
    """The icon (200 units, the big drawing) and the word beside it at half scale."""
    x, word = run(WORD, 0.0, fg)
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
    render(32).save(SITE / "favicon-32.png", optimize=True)
    touch_icon().save(SITE / "apple-touch-icon.png", optimize=True)
    # The tab shows the plate without the margins of the macOS grid.
    (SITE / "icon.svg").write_text(swap(SMALL, r'viewBox="[^"]*"', 'viewBox="96 96 832 832"'))
    (IMAGES / "vedivox-header-dark.svg").write_text(header_svg(PAPER))
    (IMAGES / "vedivox-header-light.svg").write_text(header_svg(FG_LIGHT))
    (IMAGES / "vedivox-wordmark-dark.svg").write_text(wordmark_svg(PAPER))
    (IMAGES / "vedivox-wordmark-light.svg").write_text(wordmark_svg(FG_LIGHT))
