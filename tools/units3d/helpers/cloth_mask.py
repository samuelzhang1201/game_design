"""Bake the TUNIC MASK of the land arms whose art has no exported one, for the
3D map's realm-coloured tunics (Map3DUnitDress, scenes/map3d/materials/
unit_realm_tint*.tres). The infantry's mask comes from its export
(tools/units3d/infantry_arp/tunic_mask.py), the archers', the militia's and
the commander's from theirs; these Tripo atlases have no cloth material, so
the dyed cloth is picked by an HSV window per atlas (RECIPES), median-cleaned
and feathered so seams do not alias. A recipe's `close` closes holes of that
many texels first (the trapper's studs and seams would stay red specks on a dyed
cloth).

Writes `<model>_tunic_mask.png` (L: 1 = tunic) beside each atlas and prints
the material's `tunic_luminance`: the dye's mean linear luminance, or, for a
recipe with an `anchor` box (x0, y0, x1, y1 in atlas px), its MEDIAN inside
that box. The cavalry's anchor is its horse's trapper, three fifths of its
dyed cloth and the largest on the figure: on the whole mask's mean (0.034,
the rider's darker cloth pulling it down) the trapper would draw a fifth lighter
than the realm's coats and tunics. Run from the repo root:

    python3 tools/units3d/helpers/cloth_mask.py [--preview DIR]
"""
import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageFilter

UNITS = Path("assets/3D/units")
# model -> atlas, hue window (degrees; lo > hi wraps through red), min saturation, value window (0..1)
RECIPES = {
    "cavalry": dict(atlas="cavalry/cavalry_cavalry_atlas.jpg", hue=(330, 12), sat=0.40, val=(0.15, 1.0),
                    close=2, anchor=(2048, 0, 3584, 1536)),   # the horse's region of the atlas
    "royal": dict(atlas="royal/royal_royal_atlas.jpg", hue=(100, 180), sat=0.30, val=(0.06, 1.0)),
}


def linear_luminance(rgb: np.ndarray) -> np.ndarray:
    c = rgb / 255.0
    lin = np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)
    return lin @ np.array([0.2126, 0.7152, 0.0722])


def mask_of(rgb: Image.Image, hue, sat, val, close=0, anchor=None):
    hsv = np.asarray(rgb.convert("HSV")).astype(np.float32) / 255.0
    h, s, v = hsv[..., 0] * 360.0, hsv[..., 1], hsv[..., 2]
    in_hue = (h >= hue[0]) & (h <= hue[1]) if hue[0] <= hue[1] else (h >= hue[0]) | (h <= hue[1])
    m = in_hue & (s >= sat) & (v >= val[0]) & (v <= val[1])
    img = Image.fromarray((m * 255).astype(np.uint8), "L").filter(ImageFilter.MedianFilter(3))
    if close:                                # grow, then shrink back: holes this small are cloth
        img = img.filter(ImageFilter.MaxFilter(2 * close + 1)).filter(ImageFilter.MinFilter(2 * close + 1))
    img = img.filter(ImageFilter.GaussianBlur(1.0))
    lin = linear_luminance(np.asarray(rgb).astype(np.float32))
    if anchor:
        x0, y0, x1, y1 = anchor
        lum = float(np.median(lin[y0:y1, x0:x1][m[y0:y1, x0:x1]]))
    else:
        lum = float(lin[m].mean())
    return img, lum


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--preview", type=Path)
    args = ap.parse_args()
    for model, r in RECIPES.items():
        src = UNITS / r["atlas"]
        rgb = Image.open(src).convert("RGB")
        m, lum = mask_of(rgb, r["hue"], r["sat"], r["val"], r.get("close", 0), r.get("anchor"))
        out = src.parent / f"{model}_tunic_mask.png"
        m.save(out)
        print(f"{out}  coverage {np.asarray(m).mean() / 255:.3f}  tunic_luminance {lum:.3f}")
        if args.preview:
            args.preview.mkdir(parents=True, exist_ok=True)
            red = Image.new("RGB", rgb.size, (255, 0, 0))
            Image.composite(red, rgb, m).resize((1024, 1024)).save(args.preview / f"{model}.png")


if __name__ == "__main__":
    main()
