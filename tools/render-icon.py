#!/usr/bin/env python3
import argparse
import math
import pathlib

import numpy as np
from PIL import Image

SIZE = 1024
SS = 2
N = SIZE * SS
TOOLS = pathlib.Path(__file__).resolve().parent

LIGHT = np.array([-0.5, -0.72, 0.62], np.float32)
LIGHT /= np.linalg.norm(LIGHT)
HALF = LIGHT + np.array([0.0, 0.0, 1.0], np.float32)
HALF /= np.linalg.norm(HALF)
LIGHT_XY = LIGHT[:2] / np.linalg.norm(LIGHT[:2])

LEFT = ((-0.167143, -0.027857), (0.57, 0.535714))
RIGHT = ((0.173571, 0.040714), (0.563571, 0.535714))
WIN_R = 0.192857
SPLIT = (-0.13125, 0.117857)
TILT = math.radians(15.0)
FACE = (0.0, 0.117857)
RF = 0.75
WEIGHT = 1.25
SMILE_DX = -0.115
LIGHTS = (-0.617143, 0.387857)
LIGHT_R = 0.038571
LIGHT_STEP = 0.102857
LIGHT_RELIEF = 1.6
TRAFFIC = [np.array(c, np.float32) / 255.0 for c in ((255, 95, 87), (254, 188, 46), (40, 200, 64))]

MODES = {
    "mac": dict(center=(512.0, 512.0), radius=412.0, bleed=False, shadow=(0.025, -0.06, 0.12, 0.5)),
    "ios": dict(center=(512.0, 512.0), radius=512.0, bleed=True, shadow=None),
}


def smoothstep(e0, e1, x):
    t = np.clip((x - e0) / (e1 - e0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def coverage(d_px):
    return 1.0 - smoothstep(-0.75, 0.75, d_px)


def smooth_min(a, b, k):
    h = np.clip(0.5 + 0.5 * (b - a) / k, 0.0, 1.0)
    return b * (1.0 - h) + a * h - k * h * (1.0 - h)


def sd_squircle(p, q, n=5.0):
    u, v = np.abs(p), np.abs(q)
    s = np.maximum((u ** n + v ** n) ** (1.0 / n), 1e-6)
    g = np.sqrt(u ** (2 * n - 2) + v ** (2 * n - 2)) / s ** (n - 1)
    return (s - 1.0) / np.maximum(g, 1e-6)


def sd_round_box(p, q, box, r):
    (cx, cy), (bx, by) = box
    dx = np.abs(p - cx) - (bx - r)
    dy = np.abs(q - cy) - (by - r)
    return np.hypot(np.maximum(dx, 0), np.maximum(dy, 0)) + np.minimum(np.maximum(dx, dy), 0) - r


def sd_segment(p, q, a, b):
    pax, pay = p - a[0], q - a[1]
    bax, bay = b[0] - a[0], b[1] - a[1]
    h = np.clip((pax * bax + pay * bay) / (bax * bax + bay * bay), 0.0, 1.0)
    return np.hypot(pax - bax * h, pay - bay * h)


def sd_face(p, q):
    fx, fy = (p - FACE[0]) / RF, (q - FACE[1]) / RF
    d = np.full(p.shape, 1e6, np.float32)
    for side in (-1.0, 1.0):
        d = np.minimum(d, sd_segment(fx, fy, (side * 0.36, 0.215), (side * 0.36, -0.035)) - 0.068 * WEIGHT)
    stem = sd_segment(fx, fy, (0.03, 0.17), (0.03, -0.25))
    foot = sd_segment(fx, fy, (0.03, -0.25), (-0.1, -0.25))
    d = np.minimum(d, smooth_min(stem, foot, 0.02) - 0.058 * WEIGHT)
    a, b, c = (-0.31, -0.53), (0.0, -0.7), (0.31, -0.53)
    ts = np.linspace(0.0, 1.0, 49)
    points = [((1 - t) ** 2 * a[0] + 2 * (1 - t) * t * b[0] + t * t * c[0] + SMILE_DX,
               (1 - t) ** 2 * a[1] + 2 * (1 - t) * t * b[1] + t * t * c[1]) for t in ts]
    smile = np.full(p.shape, 1e6, np.float32)
    for start, end in zip(points[:-1], points[1:]):
        smile = np.minimum(smile, sd_segment(fx, fy, start, end))
    d = np.minimum(d, smile - 0.06 * WEIGHT)
    return d * RF


def render(center, radius, bleed, shadow):
    axis = (np.arange(N, dtype=np.float32) + 0.5) / SS
    x, y = np.meshgrid(axis, axis)
    p, q = (x - center[0]) / radius, (center[1] - y) / radius

    d_body = np.full(p.shape, -10.0, np.float32) if bleed else sd_squircle(p, q)
    body_a = coverage(d_body * radius)
    xb = np.clip(-d_body / 0.12, 0.0, 1.0)
    h = np.sqrt(1.0 - (1.0 - xb) ** 2) * 0.1

    d_side = (p - SPLIT[0]) * math.cos(TILT) - (q - SPLIT[1]) * math.sin(TILT)
    side = 1.0 - coverage(d_side * radius)
    left = coverage(sd_round_box(p, q, LEFT, WIN_R) * radius)
    right = coverage(sd_round_box(p, q, RIGHT, WIN_R) * radius)
    tone = (1.0 - left) * (1.0 - side) + right * side
    window = left * (1.0 - side) + right * side

    dots = [np.hypot(p - (LIGHTS[0] + i * LIGHT_STEP), q - LIGHTS[1]) - LIGHT_R for i in range(3)]
    d_lights = dots[0]
    for dot in dots[1:]:
        d_lights = smooth_min(d_lights, dot, LIGHT_R * 0.9)
    d_face = np.minimum(sd_face(p, q), d_lights)
    d_relief = np.minimum(sd_face(p, q), d_lights * LIGHT_RELIEF)
    face = coverage(d_face * radius) * window
    du = d_relief / RF
    carve = 1.0 - smoothstep(-0.07, 0.02, du)
    lip = np.exp(-(np.maximum(du, 0.0) / 0.045) ** 2)
    h = (h + (lip * 0.011 - carve * 0.03) * RF) * radius

    gy, gx = np.gradient(h, 1.0 / SS)
    nx, ny = -gx * 1.15, -gy * 1.15
    nz = 1.0 / np.sqrt(nx * nx + ny * ny + 1.0)
    nx, ny = nx * nz, ny * nz
    ndl = nx * LIGHT[0] + ny * LIGHT[1] + nz * LIGHT[2]
    wrap = np.clip(ndl * 0.5 + 0.5, 0.0, 1.0) ** 1.35
    ndh = np.maximum(nx * HALF[0] + ny * HALF[1] + nz * HALF[2], 0.0)
    fres = (1.0 - np.clip(nz, 0.0, 1.0)) ** 3
    lxy = np.hypot(nx, ny)
    facing = np.where(lxy > 1e-4, np.maximum((nx * LIGHT_XY[0] + ny * LIGHT_XY[1]) / np.maximum(lxy, 1e-6), 0.0), 0.0)
    rim = 0.18 + 0.82 * facing * facing

    ao = 1.0 - 0.24 * np.exp(-np.maximum(d_relief, 0.0) / (0.055 * RF)) * (1.0 - carve) * window
    sheen = 0.06 * (1.0 - smoothstep(-1.0, 1.0, q))
    gloss = ndh ** 34 * 0.16 + fres * 0.06 - sheen
    paper = 0.955 * (0.6 + 0.44 * wrap)
    white = paper * ao + gloss
    white_ink = paper + gloss
    black = 0.012 + ndh ** 26 * 0.2 + fres * 0.22 * rim + wrap * 0.03

    surface = black * (1.0 - tone) + white * tone
    ink = white_ink * (1.0 - tone) + black * tone
    col = surface * (1.0 - face) + ink * face
    rgb = np.repeat(col[..., None], 3, axis=2)
    rgb[..., 2] *= 1.0 - 0.007 * tone * (1.0 - face)
    enamel = (0.62 + 0.42 * wrap) - sheen
    shine = ndh ** 34 * 0.16 + fres * 0.06
    for dot, colour in zip(dots, TRAFFIC):
        m = coverage(dot * radius)[..., None]
        rgb = rgb * (1.0 - m) + (enamel[..., None] * colour + shine[..., None]) * m

    alpha = body_a
    if shadow is not None:
        offset, inner, reach, strength = shadow
        drop = (1.0 - smoothstep(inner, reach, sd_squircle(p, q + offset))) * strength
        alpha = body_a + drop * (1.0 - body_a)
    premult = np.clip(rgb, 0.0, 1.0) * body_a[..., None]

    def down(a):
        return a.reshape(SIZE, SS, SIZE, SS, *a.shape[2:]).mean(axis=(1, 3))

    premult, alpha = down(premult), down(alpha)
    straight = np.where(alpha[..., None] > 1e-6, premult / np.maximum(alpha[..., None], 1e-6), 0.0)
    pixels = np.dstack([np.clip(straight, 0, 1) * 255, np.clip(alpha, 0, 1)[..., None] * 255]).round().astype(np.uint8)
    image = Image.fromarray(pixels)
    return image.convert("RGB") if bleed else image


def main():
    parser = argparse.ArgumentParser(description="Render the SwitchinTosh app icon masters.")
    parser.add_argument("--mac", type=pathlib.Path, default=TOOLS / "icon-1024.png")
    parser.add_argument("--ios", type=pathlib.Path, default=TOOLS / "icon-ios-1024.png")
    args = parser.parse_args()
    render(**MODES["mac"]).save(args.mac, optimize=True)
    render(**MODES["ios"]).save(args.ios, optimize=True)
    print(f"wrote {args.mac} and {args.ios}")


if __name__ == "__main__":
    main()
