"""The colours of a round building's baked atlas, brought to the new houses' stone, slate and timber,
and the game's two pictures written from it.

  python3 tools/map3d/tripo_houses/grade_atlas.py <type> [--work DIR]

It runs between tripo_houses.py's round_build and round_finish (Blender's Python has neither PIL nor
scipy). In the type's work folder (assets/3D/model_wip/blender_output/buildings/<type>/, or DIR) it
reads <type>_lod0_colour.png and <type>_kinds.json, which says for each triangle of the near level
and for each row of the far levels' strip whether it is stone, slate or timber, and writes
<type>_atlas.png. Each texel keeps its light and dark and a third of its own tint; the mean of its
kind moves to the houses' colour. A texel between the islands takes the kind nearest to it.

Then assets/3D/buildings/<type>/<type>_atlas.jpg is written from it and <type>_nrm.jpg from
<type>_lod0_normal.png.
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw
from scipy import ndimage

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__)))))
TARGET = {0: (0.392, 0.376, 0.341), 1: (0.272, 0.300, 0.331), 2: (0.360, 0.300, 0.235)}   # stone, slate, timber
KEEP_TINT, CONTRAST = 0.35, 0.85
LUM = np.array((0.299, 0.587, 0.114))


def kinds_of(data, n):
    """The kind of every texel, 1 to 3, and 0 where no triangle and no row of the strip lies."""
    label = Image.new("L", (n, n), 0)
    draw = ImageDraw.Draw(label)
    for kind, tri in data["near"]:
        draw.polygon([(u * n, (1.0 - v) * n) for u, v in tri], fill=kind + 1, outline=kind + 1)
    lab = np.asarray(label).copy()
    rows = 1.0 - (np.arange(n) + 0.5) / n                # v of each row of texels
    cols = (np.arange(n) + 0.5) / n
    of_row = np.full(n, data["strip"][-1][1])
    for v, kind in reversed(data["strip"][:-1]):
        of_row = np.where(rows < v, kind, of_row)
    strip = np.repeat(of_row[:, None], n, 1)
    half, v0, v1 = data["door"]                          # the door's boards, at the strip's half
    strip = np.where((abs(cols - 0.5) < half)[None, :] & ((rows > v0) & (rows < v1))[:, None], 2, strip)
    band = (rows >= data["band"][0] - 0.002) & (rows <= data["band"][1] + 0.002)
    lab[band] = strip[band] + 1
    return lab


def grade(img, lab):
    known = lab > 0
    near = ndimage.distance_transform_edt(~known, return_distances=False, return_indices=True)
    full = lab[near[0], near[1]] - 1
    out = img.copy()
    report = {}
    for kind, target in TARGET.items():
        own = known & (lab == kind + 1)
        if not own.any():
            continue
        mean = img[own].mean(0)
        px = img[full == kind]
        rel = np.clip((px @ LUM) / float(mean @ LUM), 1e-4, None)
        out[full == kind] = np.outer(rel ** CONTRAST, np.array(target)) + KEEP_TINT * (px - np.outer(rel, mean))
        report[kind] = {"texels": int(own.sum()), "before": mean.round(3).tolist(), "after": out[own].mean(0).round(3).tolist()}
    return out, full, report


def main():
    kind = sys.argv[1]
    work = sys.argv[sys.argv.index("--work") + 1] if "--work" in sys.argv else os.path.join(
        ROOT, "assets", "3D", "model_wip", "blender_output", "buildings", kind)
    game = os.path.join(ROOT, "assets", "3D", "buildings", kind)
    img = np.asarray(Image.open(os.path.join(work, kind + "_lod0_colour.png")).convert("RGB")).astype(np.float64) / 255.0
    data = json.load(open(os.path.join(work, kind + "_kinds.json")))
    out, full, report = grade(img, kinds_of(data, img.shape[0]))
    atlas = Image.fromarray((np.clip(out, 0, 1) * 255 + 0.5).astype(np.uint8))
    atlas.save(os.path.join(work, kind + "_atlas.png"))
    Image.fromarray((full * 100).astype(np.uint8)).resize((512, 512), Image.NEAREST).save(os.path.join(work, kind + "_atlas_kinds.png"))
    os.makedirs(game, exist_ok=True)
    atlas.save(os.path.join(game, kind + "_atlas.jpg"), quality=92, subsampling=0)
    Image.open(os.path.join(work, kind + "_lod0_normal.png")).convert("RGB").save(os.path.join(game, kind + "_nrm.jpg"), quality=95, subsampling=0)
    print(json.dumps(report))


if __name__ == "__main__":
    main()
