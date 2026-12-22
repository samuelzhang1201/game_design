"""The commander's TUNIC MASK for the map's realm tint (Map3DCommanderFigure.set_tint,
scenes/map3d/materials/unit_realm_tint_commander.tres): white on his dyed cloth, black on everything else
of the `commander_atlas` surface. Headless, reads the source and the INSTALLED atlas, changes neither
`commander.glb` nor the source file:

  Blender -b -y SOURCE.blend --python tools/units3d/commander_arp/tunic_mask.py -- ROOT [GARMENTS [SOFT_PX [OUT.png]]]

SOURCE is the exporter's (assets/3D/model_wip/blender_output/units/commander/cmd_rider_clips.blend): its low
body keeps the Tripo parts in the face attribute `part`, and its UVs are the body's region of the atlas.
Writes ROOT/assets/3D/units/commander/commander_tunic_mask.png and prints the coverage and the overlay's
`tunic_luminance`: the coat's MEDIAN linear luminance in the atlas. The other arms' masks print the mean; this
coat's baked folds are deep (mean 0.021, median 0.012), and anchored on the mean most of it would draw darker
than the same realm's soldiers.

GARMENTS (comma-separated, default TINT) picks what takes the colour, for a review bracket:
- `coat`  the sleeveless red coat (part 2), whole, less its gilt studs and edging;
- `cuffs` the same red cloth where it shows on his other parts (the bands at the mail sleeves' ends, the
  shoulder straps, the collar's edge), by colour;
- `hat`   the red hat (crown and brim), never the feather;
- `horse` the red cloth of the horse's trapper, by the cavalry's own window (tools/units3d/helpers/cloth_mask.py).
  ALONE (`-- ROOT horse`) it is the second installed mask, commander_trapper_mask.png (the horse's cloth dyed),
  worn by its own overlay (unit_realm_tint_commander_trapper.tres, the first overlay's next pass): the trapper
  is far lighter than the coat (median 0.041 against 0.012), so under the coat's anchor it draws pale and flat.
  That overlay's `tunic_luminance` is the number printed here AND the cavalry overlay's own (cloth_mask.py
  prints the same median for the cavalry's horse region): the horse is the cavalry's horse texel for texel,
  and on one anchor its trapper is the cavalry trappers' dye. Change the two together or neither.
SOFT_PX (default SOFT_PX) is the radius the mask's edge is softened outward by; OUT.png writes the mask there
instead of the game folder (a bracket's candidates).
"""
import sys
from pathlib import Path

import bpy
import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "infantry_arp"))
from tunic_mask import box, png_gray  # noqa: E402

BODY = "Commander_body"
ATLAS = (4096, 2048)                     # w, h, as game_export.py
BODY_PX = 2048                           # the body's region: the atlas's left square
HORSE = (2048, 512, 1536)                # x, y (rows bottom-up), size of the horse's region
COAT, HAT = {2}, {7, 20}
TRIM = {0, 18, 21, 22, 24, 30, 31, 33, 36, 37, 38, 39}   # collar, mail sleeves, bracers, the bands between them, shoulder straps
TINT = ("coat", "cuffs", "hat")
MARGIN_PX = 8                            # the bake's 16 px margin at 4096, in the atlas's 2048
SOFT_PX = 2                              # the edge's softening, outward only
RED = dict(hue=(330, 12), sat=0.30, val=(0.10, 1.0))      # loose: the coat's red baked onto the mail's rim is pink
GILT = dict(hue=(8, 65), sat=0.30, val=(0.30, 1.0))
TRAPPER = dict(hue=(330, 12), sat=0.40, val=(0.15, 1.0))   # cloth_mask.py's cavalry recipe: the same horse
CLOSE_PX = 2                             # the trapper's holes this small are closed


def window(rgb, hue, sat, val):
    """Texels of `rgb` (.., 3, sRGB 0..1) inside an HSV window; hue in degrees, lo > hi wraps through red."""
    hi, lo = rgb.max(-1), rgb.min(-1)
    d = np.maximum(hi - lo, 1e-6)
    r, g, b = rgb[..., 0], rgb[..., 1], rgb[..., 2]
    h = np.where(hi == r, ((g - b) / d) % 6, np.where(hi == g, (b - r) / d + 2, (r - g) / d + 4)) * 60
    s = (hi - lo) / np.maximum(hi, 1e-6)
    in_hue = (h >= hue[0]) & (h <= hue[1]) if hue[0] <= hue[1] else (h >= hue[0]) | (h <= hue[1])
    return in_hue & (s >= sat) & (hi >= val[0]) & (hi <= val[1])


def part_ids():
    """The body's part id per texel of its atlas region (BODY_PX square, rows bottom-up), -1 off the mesh."""
    me = bpy.data.objects[BODY].data
    part = np.zeros(len(me.polygons), np.int32)
    me.attributes["part"].data.foreach_get("value", part)
    uv = np.zeros(len(me.loops) * 2)
    me.uv_layers.active.data.foreach_get("uv", uv)
    uv = uv.reshape(-1, 2) * BODY_PX
    me.calc_loop_triangles()
    ids = np.full((BODY_PX, BODY_PX), -1, np.int32)
    for t in me.loop_triangles:
        tri = uv[list(t.loops)]
        x0, y0 = np.maximum(np.floor(tri.min(0)).astype(int), 0)
        x1, y1 = np.minimum(np.ceil(tri.max(0)).astype(int), BODY_PX - 1)
        gx, gy = np.meshgrid(np.arange(x0, x1 + 1) + 0.5, np.arange(y0, y1 + 1) + 0.5)
        e = [(tri[j][0] - tri[i][0]) * (gy - tri[i][1]) - (tri[j][1] - tri[i][1]) * (gx - tri[i][0])
             for i, j in ((0, 1), (1, 2), (2, 0))]
        tol = 0.75 * max(float(np.abs(tri[1] - tri[0]).max()), float(np.abs(tri[2] - tri[1]).max()), 1.0)  # a texel's reach
        inside = ((e[0] >= -tol) & (e[1] >= -tol) & (e[2] >= -tol)) | ((e[0] <= tol) & (e[1] <= tol) & (e[2] <= tol))
        ids[y0:y1 + 1, x0:x1 + 1][inside] = part[t.polygon_index]
    return ids


def _grow(a):
    out = a.copy()
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            out |= np.roll(a, (dy, dx), (0, 1))
    return out


def _median3(a):
    return np.median(np.stack([np.roll(a, (dy, dx), (0, 1)) for dy in (-1, 0, 1) for dx in (-1, 0, 1)]), axis=0) > 0.5


def tunic_mask(atlas, garments=TINT, soft_px=SOFT_PX):
    """(mask, anchor): the mask's pixels (ATLAS, rows bottom-up, 0..1) and the texels the luminance is read off
    (the coat's own; the trapper's when the horse is masked alone)."""
    ids = part_ids()
    rgb = atlas[:, :BODY_PX]
    gilt = window(rgb, **GILT)
    coat = np.isin(ids, list(COAT)) & ~gilt
    m = np.zeros_like(coat)
    if "coat" in garments:
        m |= coat
    if "hat" in garments:
        m |= np.isin(ids, list(HAT)) & ~gilt
    if "cuffs" in garments:
        trim = np.isin(ids, list(TRIM)) & ~gilt
        m |= _grow(_median3(trim & window(rgb, **RED))) & trim   # a texel wider: no pink fringe where the red meets the mail
    faces = (ids >= 0) & ~m                  # every other texel the body draws: never tinted
    o = faces.copy()
    for _ in range(MARGIN_PX):               # the bake's margin, without entering another island
        m, o = m | (_grow(m) & ~o), o | (_grow(o) & ~m)
    # the cloth's own texels fully set, softened outward only and never onto another part's faces (the militia's rule)
    soft = m.astype(np.float32)
    if soft_px > 0:
        soft = np.where(faces, 0.0, np.maximum(box(soft, soft_px), soft))
    out = np.zeros((ATLAS[1], ATLAS[0]), np.float32)
    out[:, :BODY_PX] = soft
    anchor = np.zeros((ATLAS[1], ATLAS[0]), bool)
    anchor[:, :BODY_PX] = coat
    if "horse" in garments:
        x, y, n = HORSE
        cloth = _median3(window(atlas[y:y + n, x:x + n], **TRAPPER))
        for _ in range(CLOSE_PX):            # close the cloth over its studs and seams: grow, then shrink back
            cloth = _grow(cloth)
        for _ in range(CLOSE_PX):
            cloth = ~_grow(~cloth)
        out[y:y + n, x:x + n] = box(cloth.astype(np.float32), 1)
        if tuple(garments) == ("horse",):
            anchor[:] = False
            anchor[y:y + n, x:x + n] = cloth
    return out, anchor


def main(root, garments=TINT, soft_px=SOFT_PX, out=None):
    unit = Path(root) / "assets/3D/units/commander"
    im = bpy.data.images.load(str(unit / "commander_commander_atlas.jpg"), check_existing=False)
    assert tuple(im.size) == ATLAS, im.size
    atlas = np.array(im.pixels[:], dtype=np.float32).reshape(ATLAS[1], ATLAS[0], 4)[..., :3]
    mask, anchor = tunic_mask(atlas, garments, soft_px)
    name = "commander_trapper_mask.png" if tuple(garments) == ("horse",) else "commander_tunic_mask.png"
    Path(out or unit / name).write_bytes(png_gray(mask))
    px = atlas[anchor]
    lin = np.where(px <= 0.04045, px / 12.92, ((px + 0.055) / 1.055) ** 2.4)
    print("COMMANDER_TUNIC_MASK garments %s coverage %.4f tunic_luminance %.3f" % (
        ",".join(garments), float((mask > 0.5).mean()), float(np.median(lin @ np.array([0.2126, 0.7152, 0.0722])))))


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    main(argv[0], tuple(argv[1].split(",")) if len(argv) > 1 else TINT, int(argv[2]) if len(argv) > 2 else SOFT_PX,
         argv[3] if len(argv) > 3 else None)
