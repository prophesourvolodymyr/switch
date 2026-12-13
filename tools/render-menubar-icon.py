#!/usr/bin/env python3
import argparse
import json
import math
import pathlib
from dataclasses import dataclass, replace

import numpy as np
from PIL import Image, ImageDraw, ImageFont

TOOLS = pathlib.Path(__file__).resolve().parent
IMAGESET = TOOLS.parent / "Sources" / "Switch" / "Resources" / "Assets.xcassets" / "MenuBarIcon.imageset"
POINTS = 18
TILT = math.radians(15.0)


@dataclass(frozen=True)
class Glyph:
    box: tuple = (8.0 / 9.0, 7.0 / 9.0)
    radius: float = 3.0 / 9.0
    stagger: float = 0.05
    gap: float = 0.10
    split_at: tuple = (-0.225, 0.0)
    face_center: tuple = (0.0, 0.03)
    face_scale: float = 0.8
    face_spread: float = 1.18
    face_weight: float = 1.6
    eye_extra: float = 0.035
    smile_dx: float = -0.04
    lights: tuple = (-0.66, 0.5, 0.17, 0.058)


GLYPH = Glyph()
PREVIOUS = replace(GLYPH, face_weight=1.0, eye_extra=0.0, smile_dx=-0.115, split_at=(-0.12, 0.0), gap=0.11)


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def coverage(d_px):
    return 1.0 - smoothstep(-0.5, 0.5, d_px)


def smooth_min(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1.0 - h) + a * h - k * h * (1.0 - h)


def sd_round_box(p, q, center, half, r):
    dx = np.abs(p - center[0]) - (half[0] - r)
    dy = np.abs(q - center[1]) - (half[1] - r)
    return np.hypot(np.maximum(dx, 0), np.maximum(dy, 0)) + np.minimum(np.maximum(dx, dy), 0) - r


def sd_segment(p, q, a, b):
    pax, pay = p - a[0], q - a[1]
    bax, bay = b[0] - a[0], b[1] - a[1]
    h = np.clip((pax * bax + pay * bay) / (bax * bax + bay * bay), 0.0, 1.0)
    return np.hypot(pax - bax * h, pay - bay * h)


def sd_face(p, q, glyph):
    spread = glyph.face_spread
    weight = glyph.face_weight
    extra = glyph.eye_extra
    fx = (p - glyph.face_center[0]) / glyph.face_scale
    fy = (q - glyph.face_center[1]) / glyph.face_scale
    d = np.full(p.shape, 1e6, np.float32)
    for side in (-1.0, 1.0):
        x = side * 0.36 * spread
        d = np.minimum(d, sd_segment(fx, fy, (x, 0.215 + extra), (x, -0.035 - extra)) - 0.068 * weight)
    stem = sd_segment(fx, fy, (0.03 * spread, 0.17), (0.03 * spread, -0.25))
    foot = sd_segment(fx, fy, (0.03 * spread, -0.25), (-0.1 * spread, -0.25))
    d = np.minimum(d, smooth_min(stem, foot, 0.02) - 0.058 * weight)
    a, b, c = (-0.31, -0.53), (0.0, -0.7), (0.31, -0.53)
    points = []
    for t in np.linspace(0.0, 1.0, 49):
        sx = ((1 - t) ** 2 * a[0] + 2 * (1 - t) * t * b[0] + t * t * c[0] + glyph.smile_dx) * spread
        sy = (1 - t) ** 2 * a[1] + 2 * (1 - t) * t * b[1] + t * t * c[1]
        points.append((sx, sy))
    smile = np.full(p.shape, 1e6, np.float32)
    for start, end in zip(points[:-1], points[1:]):
        smile = np.minimum(smile, sd_segment(fx, fy, start, end))
    d = np.minimum(d, smile - 0.06 * weight)
    return d * glyph.face_scale


def render(size, glyph=GLYPH, ss=None):
    ss = ss or (8 if size <= 64 else 4)
    n = size * ss
    axis = (np.arange(n, dtype=np.float32) + 0.5) / ss
    x, y = np.meshgrid(axis, axis)
    half = size / 2.0
    p, q = (x - half) / half, (half - y) / half
    px = half * ss

    d_side = (p - glyph.split_at[0]) * math.cos(TILT) - (q - glyph.split_at[1]) * math.sin(TILT)
    side = 1.0 - coverage(d_side * px)
    left = coverage(sd_round_box(p, q, (0.0, -glyph.stagger), glyph.box, glyph.radius) * px)
    right = coverage(sd_round_box(p, q, (0.0, glyph.stagger), glyph.box, glyph.radius) * px)
    tile = left * (1.0 - side) + right * side
    tile = tile * (1.0 - coverage((np.abs(d_side) - glyph.gap / 2.0) * px))

    face = coverage(sd_face(p, q, glyph) * px)
    ink = tile * (1.0 - face)

    first, height, step, radius = glyph.lights
    dots = np.full(p.shape, 1e6, np.float32)
    for i in range(3):
        dots = np.minimum(dots, np.hypot(p - (first + i * step), q - height) - radius)
    ink = ink * (1.0 - coverage(dots * px))

    return ink.reshape(size, ss, size, ss).mean(axis=(1, 3))


def to_image(alpha, colour=(255, 255, 255)):
    height, width = alpha.shape
    pixels = np.zeros((height, width, 4), np.uint8)
    pixels[..., 0], pixels[..., 1], pixels[..., 2] = colour
    pixels[..., 3] = (np.clip(alpha, 0.0, 1.0) * 255.0).round().astype(np.uint8)
    return Image.fromarray(pixels)


def write_imageset(directory, glyph=GLYPH):
    directory.mkdir(parents=True, exist_ok=True)
    for scale, suffix in ((1, ""), (2, "@2x")):
        to_image(render(POINTS * scale, glyph)).save(directory / f"menubar{suffix}.png", optimize=True)
    contents = {
        "images": [
            {"idiom": "universal", "filename": "menubar.png", "scale": "1x"},
            {"idiom": "universal", "filename": "menubar@2x.png", "scale": "2x"},
        ],
        "info": {"author": "xcode", "version": 1},
        "properties": {"template-rendering-intent": "template"},
    }
    (directory / "Contents.json").write_text(json.dumps(contents, indent=2) + "\n")


def font(size):
    for path in ("/System/Library/Fonts/SFNS.ttf", "/System/Library/Fonts/Helvetica.ttc", "/Library/Fonts/Arial.ttf"):
        try:
            return ImageFont.truetype(path, size)
        except OSError:
            continue
    return ImageFont.load_default()


def menu_bar(glyph_2x, dark, width=480):
    bar_h = 48
    background = (28, 28, 31) if dark else (236, 236, 238)
    ink = (255, 255, 255) if dark else (20, 20, 22)
    image = Image.new("RGBA", (width, bar_h), background + (255,))
    draw = ImageDraw.Draw(image)
    draw.text((14, 14), "Finder", font=font(17), fill=ink + (235,))
    mark = to_image(glyph_2x, ink)
    image.alpha_composite(mark, (130, (bar_h - mark.height) // 2))
    for left, w in ((204, 30), (262, 24)):
        draw.rounded_rectangle((left, 16, left + w, 32), radius=5, outline=ink + (150,), width=3)
    draw.text((width - 142, 14), "Sun 12:04 AM", font=font(15), fill=ink + (225,))
    return image


def preview(path):
    rows = (("Before", PREVIOUS), ("After: thicker eyes, nose and smile", GLYPH))
    cell_h = 250
    sheet = Image.new("RGBA", (980, cell_h * len(rows) + 20), (14, 14, 16, 255))
    draw = ImageDraw.Draw(sheet)
    for index, (title, glyph) in enumerate(rows):
        top = 10 + index * cell_h
        sheet.alpha_composite(Image.new("RGBA", (232, 232), (0, 0, 0, 255)), (14, top + 8))
        sheet.alpha_composite(to_image(render(208, glyph)), (26, top + 20))
        zoom = to_image(render(18, glyph)).resize((18 * 8, 18 * 8), Image.NEAREST)
        backdrop = Image.new("RGBA", zoom.size, (28, 28, 31, 255))
        backdrop.alpha_composite(zoom)
        sheet.alpha_composite(backdrop, (270, top + 20))
        small = render(36, glyph)
        sheet.alpha_composite(menu_bar(small, True), (440, top + 20))
        sheet.alpha_composite(menu_bar(small, False), (440, top + 82))
        draw.text((440, top + 152), title, font=font(22), fill=(255, 255, 255, 255))
        draw.text((440, top + 184), "real size on a dark and a light menu bar (2x)", font=font(14), fill=(160, 160, 168, 255))
        draw.text((270, top + 170), "18 px, magnified 8x", font=font(13), fill=(160, 160, 168, 255))
    sheet.convert("RGB").save(path, optimize=True)


def main():
    parser = argparse.ArgumentParser(description="Render the white-only SwitchinTosh menu bar glyph.")
    parser.add_argument("--imageset", type=pathlib.Path, default=IMAGESET)
    parser.add_argument("--preview", type=pathlib.Path)
    parser.add_argument("--no-write", action="store_true")
    args = parser.parse_args()
    if args.preview:
        args.preview.parent.mkdir(parents=True, exist_ok=True)
        preview(args.preview)
        print(f"wrote {args.preview}")
    if not args.no_write:
        write_imageset(args.imageset)
        print(f"wrote {args.imageset}")


if __name__ == "__main__":
    main()
