#!/usr/bin/env python3
"""Draws Vela's app icons and writes the asset catalog.

Vela is Latin for "sails". The mark is a sail made of sound bars, next to a mast and under a
single star. You only need this to change the icons; the PNGs are already in the repo.

    pip install cairocffi
    python3 tools/make_icons.py
"""

import json
import math
from pathlib import Path

import cairocffi as cairo

SIZE = 1024
CATALOG = Path(__file__).resolve().parent.parent / "Vela/Resources/Assets.xcassets"

# background: top-left, bottom-right; bars: top, bottom; glow: soft light behind the sail
THEMES = {
    "AppIcon": {
        "background": ((0.10, 0.07, 0.30), (0.02, 0.28, 0.38)),
        "bars": ((1.00, 0.86, 0.62), (0.98, 0.45, 0.42)),
        "glow": (0.55, 0.32, 0.85),
        "snow": False,
    },
    "AppIcon-Winter": {
        "background": ((0.62, 0.82, 0.92), (0.14, 0.38, 0.54)),
        "bars": ((1.00, 1.00, 1.00), (0.90, 0.97, 1.00)),
        "glow": (0.92, 0.98, 1.00),
        "snow": True,
    },
    "AppIcon-Blue": {
        "background": ((0.16, 0.50, 1.00), (0.03, 0.15, 0.55)),
        "bars": ((1.00, 1.00, 1.00), (0.62, 0.84, 1.00)),
        "glow": (0.45, 0.78, 1.00),
        "snow": False,
    },
}


def linear(x0, y0, x1, y1, *stops):
    gradient = cairo.LinearGradient(x0, y0, x1, y1)
    for offset, color in stops:
        gradient.add_color_stop_rgba(offset, *color)
    return gradient


def star(ctx, x, y, radius):
    """A four-pointed star with curved sides."""
    points = [(x, y - radius), (x + radius, y), (x, y + radius), (x - radius, y)]
    pull = 0.12
    ctx.move_to(*points[0])
    for i in range(4):
        x0, y0 = points[i]
        x1, y1 = points[(i + 1) % 4]
        ctx.curve_to(
            x + (x0 - x) * pull, y + (y0 - y) * pull,
            x + (x1 - x) * pull, y + (y1 - y) * pull,
            x1, y1,
        )
    ctx.close_path()


def main_sail(ctx):
    """A curved triangle: up the mast, then down the wind-filled edge."""
    ctx.move_to(590, 738)
    ctx.line_to(590, 168)
    ctx.curve_to(520, 400, 380, 600, 168, 738)
    ctx.close_path()


def front_sail(ctx):
    ctx.move_to(634, 738)
    ctx.line_to(634, 372)
    ctx.curve_to(700, 480, 780, 620, 852, 738)
    ctx.close_path()


def hull(ctx):
    ctx.move_to(178, 800)
    ctx.curve_to(372, 872, 652, 872, 846, 800)


def sound_bars(ctx, sail, right_edge, count, direction):
    """Slices a sail into upright bars, so it reads as a waveform too."""
    width, gap = 70, 22
    ctx.save()
    sail(ctx)
    ctx.clip()
    for index in range(count):
        offset = index * (width + gap)
        x = right_edge - width - offset if direction < 0 else right_edge + offset
        ctx.rectangle(x, 0, width, SIZE)
    ctx.fill()
    ctx.restore()


def draw(theme, mode):
    """`mode` is light, dark or tinted. Tinted icons are grayscale; iOS adds the color."""
    surface = cairo.ImageSurface(cairo.FORMAT_RGB24, SIZE, SIZE)
    ctx = cairo.Context(surface)

    if mode == "light":
        start, end = theme["background"]
    elif mode == "dark":
        start, end = (0.08, 0.08, 0.11), (0.02, 0.02, 0.04)
    else:
        start, end = (0.12, 0.12, 0.12), (0.03, 0.03, 0.03)
    ctx.set_source(linear(0, 0, SIZE, SIZE, (0, (*start, 1)), (1, (*end, 1))))
    ctx.paint()

    glow = theme["glow"] if mode != "tinted" else (1, 1, 1)
    strength = {"light": 0.50, "dark": 0.22, "tinted": 0.10}[mode]
    radial = cairo.RadialGradient(560, 430, 0, 560, 430, 560)
    radial.add_color_stop_rgba(0, *glow, strength)
    radial.add_color_stop_rgba(1, *glow, 0)
    ctx.set_source(radial)
    ctx.paint()

    if theme["snow"]:
        flakes = [
            (130, 180, 15), (300, 110, 10), (470, 210, 8), (180, 420, 10), (110, 640, 13), (880, 330, 12),
            (930, 560, 9), (850, 120, 9), (948, 806, 12), (330, 330, 7), (150, 900, 9), (520, 940, 11),
            (780, 930, 8), (330, 950, 7), (960, 200, 7),
        ]
        for x, y, radius in flakes:
            ctx.arc(x, y, radius, 0, 2 * math.pi)
            ctx.set_source_rgba(1, 1, 1, 0.9 if mode == "light" else 0.45)
            ctx.fill()

    if mode == "tinted":
        top, bottom = (1, 1, 1), (0.62, 0.62, 0.62)
    elif mode == "dark" and theme["snow"]:
        top, bottom = (1, 1, 1), (0.60, 0.84, 0.96)
    else:
        top, bottom = theme["bars"]
    ink = linear(0, 240, 0, 800, (0, (*top, 1)), (1, (*bottom, 1)))

    ctx.set_source(ink)
    sound_bars(ctx, main_sail, 590, 5, -1)
    sound_bars(ctx, front_sail, 634, 3, 1)
    hull(ctx)
    ctx.set_line_width(48)
    ctx.set_line_cap(cairo.LINE_CAP_ROUND)
    ctx.stroke()

    star(ctx, 772, 250, 92)
    ctx.set_source_rgb(1, 1, 1)
    ctx.fill()
    return surface


def write_json(path, content):
    path.write_text(json.dumps(content, indent=2) + "\n")


def main():
    info = {"author": "xcode", "version": 1}
    CATALOG.mkdir(parents=True, exist_ok=True)
    write_json(CATALOG / "Contents.json", {"info": info})

    for name, theme in THEMES.items():
        folder = CATALOG / f"{name}.appiconset"
        folder.mkdir(exist_ok=True)
        images = []
        for mode in ("light", "dark", "tinted"):
            file_name = f"{name}-{mode}.png"
            draw(theme, mode).write_to_png(str(folder / file_name))
            image = {"filename": file_name, "idiom": "universal", "platform": "ios", "size": "1024x1024"}
            if mode != "light":
                image["appearances"] = [{"appearance": "luminosity", "value": mode}]
            images.append(image)
        write_json(folder / "Contents.json", {"images": images, "info": info})

    def color(red, green, blue):
        parts = {"red": red, "green": green, "blue": blue, "alpha": 1.0}
        return {"color-space": "srgb", "components": {key: f"{value:.3f}" for key, value in parts.items()}}

    for name, value in {"AccentColor": color(0.98, 0.45, 0.42), "LaunchBackground": color(0, 0, 0)}.items():
        folder = CATALOG / f"{name}.colorset"
        folder.mkdir(exist_ok=True)
        write_json(folder / "Contents.json", {"colors": [{"idiom": "universal", "color": value}], "info": info})


if __name__ == "__main__":
    main()
