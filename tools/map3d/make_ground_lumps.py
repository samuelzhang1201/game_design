#!/usr/bin/env python3
"""The bare ground's two wrapping tiles (Map3DGroundGrain): stones and clods of earth.

Each lump is a ball with faces struck off it, laid on the tile where it stands above what is
there already. RG is the surface's slope along the tile's x and y (0.5 flat), B its shade (its own
tone and the dark of the gaps), A how much of a lump is there. numpy and Pillow; the same seed
writes the same tiles.

    python3 tools/map3d/make_ground_lumps.py     # writes assets/3D/terrain/textures/ground_*.png
"""
import os

import numpy as np
from PIL import Image

OUT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "3D", "terrain", "textures")
PX = 1024


def blur(a: np.ndarray, sigma: float) -> np.ndarray:
    """A gaussian over a tile that wraps."""
    fy, fx = np.fft.fftfreq(PX)[:, None], np.fft.rfftfreq(PX)[None]
    return np.fft.irfft2(np.fft.rfft2(a) * np.exp(-2 * (np.pi * sigma) ** 2 * (fy**2 + fx**2)), s=(PX, PX))


def tile(metres: float, sizes: list, roundness: float, gap_dark: float, seed: int) -> Image.Image:
    """`sizes`: (a lump's mean width in metres, how many), the largest first; `metres` the tile's side."""
    r = np.random.default_rng(seed)
    px = PX / metres
    high = np.zeros((PX, PX), np.float32)
    tone = np.ones((PX, PX), np.float32)
    for size, count in sizes:
        for _ in range(count):
            half = size * r.uniform(0.55, 1.25) / 2
            k = int(half * px * 1.5) + 2
            cx, cy = r.uniform(0, PX, 2)
            y, x = np.mgrid[int(cy) - k:int(cy) + k + 1, int(cx) - k:int(cx) + k + 1]
            dx, dy = (x - cx) / px / half, (y - cy) / px / half
            a = r.uniform(0, 2 * np.pi)
            u = dx * np.cos(a) - dy * np.sin(a)
            v = (dx * np.sin(a) + dy * np.cos(a)) * r.uniform(1.0, 1.7)
            h = 1.05 - (u * u + v * v) * roundness
            for j in range(9):  # the faces struck off it, round its sides
                t = j * 2 * np.pi / 9 + r.uniform(-0.35, 0.35)
                steep = r.uniform(0.5, 2.2)
                h = np.minimum(h, (r.uniform(0.62, 0.95) - (u * np.cos(t) + v * np.sin(t))) * steep)
            h = np.minimum(h, r.uniform(0.35, 0.7) + u * r.uniform(-0.25, 0.25) + v * r.uniform(-0.25, 0.25))
            h = h * half * 0.95
            yy, xx = y % PX, x % PX
            over = h > high[yy, xx] + 0.02 * size * r.uniform(0, 1)
            high[yy[over], xx[over]] = h[over]
            tone[yy[over], xx[over]] = r.uniform(0.8, 1.2)
    h = blur(high, 0.8)
    gx = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) * px / 2
    gy = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) * px / 2
    z = 1 / np.sqrt(1 + gx * gx + gy * gy)
    gaps = np.clip(1 - (blur(high, px * 0.35) - high) * gap_dark, 0.35, 1.12)
    there = np.clip(high / (0.12 * sizes[0][0]), 0, 1)
    out = np.stack([0.5 - 0.5 * gx * z, 0.5 - 0.5 * gy * z, np.clip(blur(tone, 0.7) * gaps * 0.62, 0, 1), there], -1)
    return Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8))


if __name__ == "__main__":
    # the sides are the ground look's grain_stones_m and grain_clods_m
    tile(56, [(4.6, 34), (2.6, 330), (1.4, 2100), (0.75, 6500), (0.45, 6000)], 0.9, 1.5, 4).save(
        os.path.join(OUT, "ground_stones.png"), optimize=True)
    tile(40, [(1.3, 420), (0.8, 2600), (0.5, 6500), (0.32, 5000)], 1.0, 2.2, 9).save(
        os.path.join(OUT, "ground_clods.png"), optimize=True)
