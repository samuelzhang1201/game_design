#!/usr/bin/env python3
"""Cut the WAR TABLE's materials out of their generated pictures.

The pictures are rows U-202, U-208 and U-209 of assets/imagegen/ui_material_prompts.csv
(git-ignored output of generate.py; --src names their folder). Written to
assets/2D/ui/war_table/:

  vellum.jpg         the calfskin every sheet of paper is a window of (PaperStyle):
                     the picture's middle, clear of its dark rim, enlarged, its
                     fine grain laid on again at the final size.
  leather_frame.png  the talk box's border (ScaledNineSlice, source_inset 98):
                     stamped leather and brass corners round a clear opening, the
                     leather's own shadow falling inwards on what lies in it.
  bookmark_cloth.png, bookmark_cord.png
                     the bookmark's undyed cloth and its gold cord on one frame
                     (RibbonStyle): the cloth is dyed in the game, the cord is not.

and to assets/2D/ui/missive_board/:

  letter_aged.png    the open letter on the desk and in the report popup
                     (ScaledNineSlice, source_inset 96, scale 4.5): the same vellum
                     inside a ruled ink border.

Run from the repo root: python3 tools/art/ui_material_art.py --src <folder>
Seeded, so a rerun writes the same files.
"""
import argparse
import os

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
TABLE = os.path.join(ROOT, "assets/2D/ui/war_table")
BOARD = os.path.join(ROOT, "assets/2D/ui/missive_board")

VELLUM = "U-209_skin-surface_ui_material_zimage_s954159498.png"
FRAME = "U-208_leather-frame_ui_material_qwen2512desk4_s954159497.png"
CLOTH = "U-202_cloth-braid_ui_material_zimage_s954159497.png"

# The skin's middle on the 1536x1024 picture, and the size it is installed at:
# the map's sheet is 1256 design px wide, drawn up to 3x.
VELLUM_BOX = (110, 90, 1440, 921)
VELLUM_SIZE = (2400, 1500)
# The mean the skin is brought to, light enough for the paper's ink.
VELLUM_MEAN = (219, 199, 161)

# The frame's outer edge on its 1536x768 picture; in from it, where the leather
# ends and where its shadow on the page has died away (= the nine-slice's inset).
FRAME_BOX = (447, 60, 1075, 693)
LEATHER_PX = (56, 57, 50, 47)  # left, top, right, bottom
SHADOW_PX = 98

# The pennon on its 832x1248 picture: the two shoulders of the rod's lower edge,
# the two shoulders of the foot and its point.
CLOTH_OUTLINE = [(130, 141), (715, 141), (717, 925), (421, 1160), (125, 918)]
CLOTH_WIDTH = 192  # the widest bookmark is ~62 design px, drawn up to 3x


def _read(src: str, name: str) -> Image.Image:
    return Image.open(os.path.join(src, name)).convert("RGB")


def _image(a: np.ndarray) -> Image.Image:
    return Image.fromarray(np.clip(a, 0, 255).astype("uint8"))


def vellum(src: str) -> Image.Image:
    im = _read(src, VELLUM).crop(VELLUM_BOX).resize(VELLUM_SIZE, Image.LANCZOS)
    a = np.asarray(im).astype(float)
    a = (a - a.mean(axis=(0, 1))) * 1.25 + np.array(VELLUM_MEAN)
    # the grain an enlarged picture has lost: fine hair and coarser follicles, each
    # layer noise drawn at its own coarseness and enlarged smoothly
    rng = np.random.default_rng(11)
    w, h = VELLUM_SIZE
    grain = np.zeros((h, w))
    for coarse, weight in ((1, 1.6), (2, 2.4), (5, 1.6)):
        small = _image(rng.normal(128, 40, (h // coarse, w // coarse)))
        n = np.asarray(small.resize((w, h), Image.BICUBIC)).astype(float)
        grain += (n - n.mean()) / n.std() * weight
    return _image(a + grain[..., None])


def leather_frame(src: str) -> Image.Image:
    im = _read(src, FRAME).crop(FRAME_BOX)
    w, h = im.size
    a = np.asarray(im).astype(float)
    # the rounded brass corners: the studio's grey outside them is flooded clear
    ground = im.copy()
    for at in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
        ImageDraw.floodfill(ground, at, (255, 0, 255), thresh=40)
    g = np.asarray(ground)
    outside = (g[..., 0] == 255) & (g[..., 1] == 0) & (g[..., 2] == 255)
    y, x = np.mgrid[0:h, 0:w]
    corner = np.minimum(x, w - 1 - x) + np.minimum(y, h - 1 - y) < 26
    solid = Image.fromarray(((~(outside & corner)) * 255).astype("uint8")).filter(ImageFilter.GaussianBlur(0.8))
    left, top, right, bottom = LEATHER_PX
    clear = np.minimum(np.minimum(x - left, w - 1 - x - right), np.minimum(y - top, h - 1 - y - bottom))
    leather = np.clip(0.5 - clear, 0, 1)
    # the light is upper left: the top and left strips throw the deeper shade
    lit_side = (np.minimum(x, y) < np.minimum(w - 1 - x, h - 1 - y))
    shade = np.clip(1 - clear / (SHADOW_PX - max(LEATHER_PX)), 0, 1) ** 2.2 * np.where(lit_side, 0.62, 0.34)
    alpha = np.maximum(leather, shade) * 255
    rgb = a * leather[..., None] + np.array([28, 15, 6]) * (1 - leather[..., None])
    out = _image(np.dstack([rgb, np.minimum(alpha, np.asarray(solid))]))
    return out


def bookmark(src: str) -> tuple:
    im = _read(src, CLOTH)
    a = np.asarray(im).astype(float)
    mask = Image.new("L", im.size, 0)
    ImageDraw.Draw(mask).polygon(CLOTH_OUTLINE, fill=255)
    box = mask.getbbox()
    chroma = a.max(2) - a.min(2)
    gold = np.clip((chroma - 52) / 30, 0, 1)
    # undyed and even in tone, so the dye alone sets the bookmark's colour
    tone = 236 * (0.86 + (a.mean(2) / 205 - 1) * 0.8)
    height = round((box[3] - box[1]) * CLOTH_WIDTH / (box[2] - box[0]))

    def fit(rgb: np.ndarray, alpha: np.ndarray) -> Image.Image:
        art = _image(rgb).crop(box).resize((CLOTH_WIDTH, height), Image.LANCZOS)
        art = art.filter(ImageFilter.UnsharpMask(1, 40, 2))
        art.putalpha(_image(alpha).crop(box).resize((CLOTH_WIDTH, height), Image.LANCZOS))
        return art

    m = np.asarray(mask).astype(float)
    return fit(np.dstack([tone] * 3), m), fit(a * 0.86, m * gold)


def letter(skin: Image.Image) -> Image.Image:
    w, h = 768, 1152
    im = skin.crop((600, 0, 1600, 1500)).resize((w, h), Image.LANCZOS)
    a = np.asarray(im).astype(float)
    y, x = np.mgrid[0:h, 0:w]
    depth = np.minimum(np.minimum(x, w - 1 - x), np.minimum(y, h - 1 - y))
    rim = (np.clip(1 - depth / 52.0, 0, 1) ** 2 * 0.5)[..., None]
    im = _image(a * (1 - rim) + np.array([112, 74, 36]) * rim)
    ink = Image.new("L", (w, h), 0)
    d = ImageDraw.Draw(ink)
    d.rectangle([45, 45, w - 46, h - 46], outline=190, width=5)
    d.rectangle([57, 57, w - 58, h - 58], outline=120, width=2)
    im.paste((74, 48, 28), (0, 0), ink.filter(ImageFilter.GaussianBlur(0.8)))
    return im


def main() -> None:
    p = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    p.add_argument("--src", default=os.path.join(ROOT, "assets/imagegen/out/ui/material"))
    a = p.parse_args()
    skin = vellum(a.src)
    skin.save(os.path.join(TABLE, "vellum.jpg"), quality=90)
    leather_frame(a.src).save(os.path.join(TABLE, "leather_frame.png"), optimize=True)
    cloth, cord = bookmark(a.src)
    cloth.save(os.path.join(TABLE, "bookmark_cloth.png"), optimize=True)
    cord.save(os.path.join(TABLE, "bookmark_cord.png"), optimize=True)
    letter(skin).save(os.path.join(BOARD, "letter_aged.png"), optimize=True)
    print("wrote the materials: frame", FRAME_BOX[2] - FRAME_BOX[0], "x", FRAME_BOX[3] - FRAME_BOX[1],
          "bookmark", cloth.size, "foot share %.3f" % ((1160 - 925) / (1160 - 141)))


if __name__ == "__main__":
    main()
