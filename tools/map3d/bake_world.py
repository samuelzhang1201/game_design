"""Bake a map pack into Terrain3D import maps at campaign scale
(50 m per pack px, a 128 x 46 km world, vertex every 20 m).

Writes <map3d_dir>/bake/ (data/world/maps.csv map3d_dir, default assets/3D/terrain/<map>):
  height.r32    float32 metres, row-major, padded onto whole regions
  height_war.r16  float16 metres over the pack's own vertices (no padding):
                the WAR ROOM's heights (WarBake), small enough to commit
  control.r32   float32 carrying Terrain3D control bits (base/overlay/blend)
  color.rgba8   Terrain3D colour map: sRGB multiplier on the ground + roughness
  world.json    sizes, vertex spacing, world origin of pack px (0,0)
  rivers.json   each river's water line, source -> mouth, in world metres
Its look rules live in data/screens/map3d/map3d_bake.csv and in constants here;
build_terrain.gd only imports.
  python3 tools/map3d/bake_world.py [--map ID]   (default: data/world/maps.csv is_default)

The LAND does NOT read world_relief.png: its synthesized detail
(16 px wavelength, 22 height units) at 50 m/px is a
660 m bump every 800 m — a blanket of bubbles. The land is the pack's
own cell heights, smoothed, plus ridges made for this scale.
"""
import argparse
import csv
import json
import math
import multiprocessing
import os
import pickle
import statistics
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor

import numba
import numpy as np
from PIL import Image, ImageDraw

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from packs import default_pack, map3d_dir  # noqa: E402
import data_index  # noqa: E402
import bake_castles  # noqa: E402
import bake_farmsteads  # noqa: E402
import bake_quays  # noqa: E402
import bake_things  # noqa: E402
import bake_walls  # noqa: E402
import bake_works  # noqa: E402
import bake_houses  # noqa: E402
import bake_streets  # noqa: E402
import landform  # noqa: E402
import taken_ground  # noqa: E402
from taken_ground import smooth_open  # noqa: E402
import bake_inputs  # noqa: E402

TEX = os.path.join(ROOT, "assets", "3D", "terrain", "textures")
RULES_PATH = os.path.join(ROOT, "data", "screens", "map3d", "map3d_bake.csv")
SEED = 954159497         # a look, never simulation: the same for every pack

M_PER_PX = 50.0          # world metres per pack px
VERTEX_M = 20.0          # Terrain3D vertex_spacing
REGION = 256             # Terrain3D region_size (vertices)
def _balance(key):
    """A balance value — the engine's Elevation reads the same row."""
    return data_index.balance()[key]


SEA_LEVEL = _balance("elevation_sea_level")        # Azgaar height of the waterline
LAND_M_PER_UNIT = _balance("elevation_m_per_unit")  # ~2400 m for the highest cells
SEA_M_PER_UNIT = 15.0    # ~300 m for the deepest sea
BASE_BLUR_PX = 7         # box radius (pack px, twice) turning cells (~26 px) into landforms

# Ridges at campaign scale: ridged value noise, values in map3d_bake.csv
# relief_ridge_*.
def relief_waves(rules):
    """The ridged noise's octave wavelengths in metres (relief_ridge_waves_m,
    a | list), coarse to fine."""
    return tuple(float(w) for w in str(rules["relief_ridge_waves_m"]).split("|") if w.strip())

WEIGHT_BLUR_PX = 5       # box radius (pack px) softening biome weights (3 leaves 50 m stair-steps on forest edges)
BEACH_M = 100.0          # sand reaches this far inland
BEACH_MAX_M = 40.0       # and no higher

# Texture ids = build_terrain.gd TEXTURES order.
CLIFF, GRASS, LEAVES, DIRT, ROCKY, SOIL, SAND, FOREST, SNOW, CROP = range(10)
# Variant sets: the grass and the
# crops wear several interchangeable low-feature pictures, mixed by split_variants
# on slow noise so no two neighbouring tiles repeat one picture; the grass on high
# ground takes the upland turfs.
GRASS_B, GRASS_C, UPTURF_A, UPTURF_B, CROP_B = range(10, 15)
# The high ground: grey scree under the snow
# caps and broken ridges and gullies on the high plateaus.
SCREE, RIDGE = 15, 16
NT = 17
TEXTURE_KEYS = ["p3_rock_face",   # a FRONTAL rock face: Terrain3D projects it on the steep faces, where an aerial picture streaks
                "g2_meadow_a", "dry_decay_leaves", "dirt_floor", "aerial_upland",
                "excavated_soil_wall", "sand_03", "aerial_canopy",
                "p2_snow",   # the snow line: snow with rock ribs
                # the crops (open fields): a pale straw ground that
                # each field's tint darkens to its crop's colour
                "g2_crop_a",
                # the variant sets (split_variants)
                "g2_meadow_b", "g2_meadow_c", "g2_upturf_a", "g2_upturf_b", "g2_crop_b",
                # the high ground: scree, ridge and gully
                "p2_scree", "p2_ridge"]
BIOME_MIX = {
    1: {SAND: 1.0},
    2: {DIRT: 0.8, ROCKY: 0.2},
    3: {GRASS: 0.5, DIRT: 0.5},
    4: {GRASS: 1.0},
    5: {FOREST: 0.5, GRASS: 0.5},
    6: {FOREST: 0.75, LEAVES: 0.25},
    7: {FOREST: 0.8, GRASS: 0.2},
    8: {FOREST: 0.8, LEAVES: 0.2},
    9: {FOREST: 0.6, LEAVES: 0.2, DIRT: 0.2},
    10: {DIRT: 0.5, ROCKY: 0.5},
    11: {SNOW: 1.0},
    12: {GRASS: 0.5, DIRT: 0.5},
    13: {GRASS: 0.75, ROCKY: 0.25},
    14: {GRASS: 0.3, ROCKY: 0.4, CLIFF: 0.3},
    15: {SNOW: 0.8, CLIFF: 0.2},
}
SLOPE_ROCKY = (0.86, 0.96)   # land slope percentiles (rock only on the steepest, or the scarps read as one grey ring)
SLOPE_CLIFF = (0.96, 0.995)

# COLOUR MAP: what each texture should read as from far away (sRGB). Terrain3D
# multiplies the ground by the map, so a target is reached by the ratio to the
# texture's own mean colour, in linear light, and can only darken.
FAR_COLOR = {
    CLIFF: "#7E7B77", GRASS: "#747A40", LEAVES: "#4E4A2C", DIRT: "#9A7A55",
    ROCKY: "#7A7656", SOIL: "#5E4A30", FOREST: "#5C6C36",
}
# a variant reaches its class's far colour, so the far view is the same whichever is drawn
FAR_COLOR.update({GRASS_B: FAR_COLOR[GRASS], GRASS_C: FAR_COLOR[GRASS],
                  UPTURF_A: FAR_COLOR[GRASS], UPTURF_B: FAR_COLOR[GRASS],
                  SCREE: "#85827A", RIDGE: FAR_COLOR[ROCKY]})   # the scree a grey margin under the caps
CROP_TEXTURES = (CROP, CROP_B)   # the crops wear their own tint (sow_patchwork), never a far colour
# each class's pictures (split_variants), the class the control map ranks
VARIANT_SETS = ((GRASS, GRASS_B, GRASS_C, UPTURF_A, UPTURF_B), CROP_TEXTURES)  # SAND's, SNOW's and CLIFF's are data/screens/map3d/map3d_bake.csv far_color_sand / _snow / _cliff
MACRO_WAVE_M = 9000.0    # large patches of lighter and darker country
# (their depth and the green-yellow drift are data/screens/map3d/map3d_bake.csv macro_*)


def box(a, r):
    """Mean over the (2r+1) square, clipped at the edges."""
    if r <= 0:
        return a.astype(np.float32)
    out = a.astype(np.float64)
    for axis in (0, 1):
        pad = [(1, 0) if ax == axis else (0, 0) for ax in (0, 1)]
        c = np.cumsum(np.pad(out, pad), axis=axis)
        n = out.shape[axis]
        idx = np.arange(n)
        hi = np.minimum(idx + r + 1, n)
        lo = np.maximum(idx - r, 0)
        if axis == 0:
            out = (c[hi, :] - c[lo, :]) / (hi - lo)[:, None]
        else:
            out = (c[:, hi] - c[:, lo]) / (hi - lo)[None, :]
    return out.astype(np.float32)


MOST_THREADS = 4   # of whole-map arrays at once: each holds a gigabyte or so


def side_by_side(jobs, work, items):
    """work(item) for each of `items` in `jobs` threads: for whole-array numpy
    steps, which free the interpreter, that write to ground of their own."""
    with ThreadPoolExecutor(max_workers=min(max(jobs, 1), MOST_THREADS)) as pool:
        return list(pool.map(work, items))


def resize(a, w, h):
    return np.asarray(Image.fromarray(a.astype(np.float32), mode="F").resize((w, h), Image.BICUBIC),
                      dtype=np.float32)


def variant_shares(noises, sharp):
    """Soft one-hot shares of len(noises) variants: each vertex goes mostly to
    the variant whose noise is highest there, fading into its neighbour over
    a band `sharp` narrows (a softmax of sharp x the noises), so a change of
    picture is a blend across a few vertices, never a 20 m step."""
    e = [np.exp(sharp * (n - 1.0)) for n in noises]
    total = sum(e)
    return [x / total for x in e]


def split_variants(tw, height, rules):
    """Spread the grass and the crops over their variant sets:
    the grass on low ground over
    GRASS / GRASS_B / GRASS_C, on high ground (variant_upland_lo_m ..
    _hi_m) over the two upland turfs; the crops over CROP / CROP_B. Each
    set by its own slow noises (variant_wave_m, crop_variant_wave_m) and
    variant_sharp; weights only move between pictures of one class, so the
    colour map and the far view do not change. In place."""
    vh, vw = tw.shape[:2]
    wave = rules["variant_wave_m"] / VERTEX_M
    sharp = rules["variant_sharp"]
    rngs = [np.random.default_rng(SEED + 61 + i) for i in range(6)]
    up = np.clip((height - rules["variant_upland_lo_m"])
                 / max(rules["variant_upland_hi_m"] - rules["variant_upland_lo_m"], 1e-6), 0, 1)
    grass = tw[..., GRASS].copy()
    low, high = grass * (1.0 - up), grass * up
    del up, grass
    for t, s in zip((GRASS, GRASS_B, GRASS_C),
                    variant_shares([value_noise(rngs[i], vw, vh, wave) for i in range(3)], sharp)):
        tw[..., t] = low * s
    for t, s in zip((UPTURF_A, UPTURF_B),
                    variant_shares([value_noise(rngs[3 + i], vw, vh, wave) for i in range(2)], sharp)):
        tw[..., t] = high * s
    del low, high
    crop = tw[..., CROP].copy()
    cwave = rules["crop_variant_wave_m"] / VERTEX_M
    for t, s in zip(CROP_TEXTURES,
                    variant_shares([value_noise(rngs[5], vw, vh, cwave),
                                    1.0 - value_noise(rngs[5], vw, vh, cwave)], sharp)):
        tw[..., t] = crop * s


def lead_variants(s):
    """The weights the control map ranks: in each variant set the leading
    picture stands for its whole class (the set's total) and the others keep
    their share of it, so a class split over its pictures competes with the
    other layers exactly as it does whole — split thin it would lose the vertex to
    dirt, crops or rock (tan patches over the grass). The
    colour map keeps the true weights. A copy."""
    s = s.copy()
    for idx in VARIANT_SETS:
        fam = s[..., list(idx)]
        top = fam.max(axis=2, keepdims=True)
        tot = fam.sum(axis=2, keepdims=True)
        s[..., list(idx)] = np.where(top > 0, fam * (tot / np.maximum(top, 1e-12)), 0.0)
    return s


def value_noise(rng, w, h, wave):
    """Smooth noise in 0..1 with features `wave` samples across."""
    gw, gh = int(w / wave) + 4, int(h / wave) + 4
    grid = rng.random((gh, gw), dtype=np.float32)
    big = resize(grid, int(gw * wave), int(gh * wave))
    ox, oy = rng.integers(0, int(wave)), rng.integers(0, int(wave))
    return np.clip(big[oy:oy + h, ox:ox + w], 0, 1)


def terrace(height, ramp, land, from_coast, rules, vw, vh, courses=()):
    """Fold the high ground into plateaus and escarpments:
    above terrace_from_m the height is stepped every terrace_step_m, each step
    a flat top and a face that takes terrace_face of the step, the steps'
    edges warped by a slow noise (terrace_warp_*) so a face does not follow a
    contour, and all of it mixed in only where a coarse noise mask allows
    (terrace_mask_*) — not every hill is a mesa. Held off the coast like the
    ridges, and done before the rivers carve, so a river cuts a gorge through
    a step. LOOK only: the engine's heights are the cells' (Elevation), and
    the slope percentiles that pick cliff and scree follow the new faces.
    Its own random stream, so nothing sown after it moves.

    The step height drifts with a slow noise
    (terrace_step_jitter) so the steps are not stair-regular; only ground
    whose local top clears terrace_min_steps steps is terraced (a lone
    hilltop crossing one level becomes a flat "pill"); and the terraces are
    held off the rivers over terrace_river_fade_m like the ridges, since a
    river carved through a face leaves a black slot.

    Terraces read as contour
    lines where every region steps at the same levels — so the levels
    themselves drift by region (terrace_level_jitter steps, a slow noise),
    and no slope takes more than terrace_max_steps steps above its region's
    first level (above them the ground is its own again, eased over a
    step)."""
    strength = rules.get("terrace_strength", 0.0)
    if strength <= 0.0:
        return height
    trng = np.random.default_rng(int(rules["terrace_seed"]))
    base = rules["terrace_from_m"]
    step = rules["terrace_step_m"] * (1.0 + rules["terrace_step_jitter"]
        * (value_noise(trng, vw, vh, rules["terrace_step_wave_m"] / VERTEX_M) * 2.0 - 1.0))
    warp = (value_noise(trng, vw, vh, rules["terrace_warp_wave_m"] / VERTEX_M) * 2.0 - 1.0) \
        * rules["terrace_warp_m"]
    mask = value_noise(trng, vw, vh, rules["terrace_mask_wave_m"] / VERTEX_M)
    lo, hi = rules["terrace_mask_lo"], rules["terrace_mask_hi"]
    t = np.clip((mask - lo) / max(hi - lo, 1e-6), 0, 1)
    mask = t * t * (3 - 2 * t)
    mask *= np.clip((height - base) / rules["terrace_fade_m"], 0, 1) * from_coast
    mask *= np.clip((local_top(height, rules["terrace_top_reach_m"] / VERTEX_M) - base)
                    / (rules["terrace_min_steps"] * rules["terrace_step_m"]) - 1.0, 0, 1)
    if len(courses):
        mask *= river_fade(courses, vw, vh, rules["terrace_river_fade_m"] / VERTEX_M,
                           rules["river_head_m"] / VERTEX_M, rules["river_head_share"])
    level = (value_noise(trng, vw, vh, rules["terrace_level_wave_m"] / VERTEX_M) * 2.0 - 1.0) \
        * rules["terrace_level_jitter"] * step
    # the rim broken (one unbroken scarp rings the
    # plateau like a crater wall): a finer warp cuts bays and spurs into the
    # edge, and in stretches the face eases into a slope (own stream: the
    # terraces above stay as they were)
    brng = np.random.default_rng(int(rules["terrace_seed"]) + 1)
    if rules.get("terrace_gully_m", 0.0) > 0.0:
        warp = warp + (value_noise(brng, vw, vh, rules["terrace_gully_wave_m"] / VERTEX_M) * 2.0 - 1.0) \
            * rules["terrace_gully_m"]
    soft = np.zeros_like(height)
    if rules.get("terrace_soften", 0.0) > 0.0:
        sn = value_noise(brng, vw, vh, rules["terrace_soften_wave_m"] / VERTEX_M)
        soft = np.clip((sn - 0.45) / 0.25, 0, 1) * rules["terrace_soften"]
    hw = (height - base - level + warp) / step
    mask *= np.clip(rules["terrace_max_steps"] + 1.0 - hw, 0, 1)
    k = np.floor(hw)
    f = hw - k
    w = rules["terrace_face"] + (0.95 - rules["terrace_face"]) * soft
    u = np.clip((f - (1.0 - w)) / w, 0, 1)
    stepped = base + level + (k + u * u * (3 - 2 * u)) * step
    out = height + strength * mask * (stepped - height)
    return np.where(ramp >= 1.0, out, height).astype(np.float32)


def local_top(a, reach):
    """The highest value within about `reach` samples of each sample: a block
    maximum over reach-sized blocks, dilated one block, upsampled — coarse,
    which is all a mask needs."""
    b = max(int(reach), 1)
    h, w = a.shape
    ph, pw = -(-h // b) * b, -(-w // b) * b
    pad = np.full((ph, pw), -1e9, dtype=np.float32)
    pad[:h, :w] = a
    blk = pad.reshape(ph // b, b, pw // b, b).max(axis=(1, 3))
    d = blk.copy()
    d[1:] = np.maximum(d[1:], blk[:-1]); d[:-1] = np.maximum(d[:-1], blk[1:])
    e = d.copy()
    e[:, 1:] = np.maximum(e[:, 1:], d[:, :-1]); e[:, :-1] = np.maximum(e[:, :-1], d[:, 1:])
    return resize(e, pw, ph)[:h, :w]


def distance_steps(mask, steps):
    """For each cell, how many 4-neighbour dilations of `mask` reach it (capped)."""
    dist = np.full(mask.shape, steps, dtype=np.float32)
    m = mask.copy()
    dist[m] = 0
    for s in range(1, steps):
        n = m.copy()
        n[1:, :] |= m[:-1, :]
        n[:-1, :] |= m[1:, :]
        n[:, 1:] |= m[:, :-1]
        n[:, :-1] |= m[:, 1:]
        dist[n & ~m] = s
        m = n
    return dist


def srgb_to_lin(c):
    c = np.asarray(c, dtype=np.float64)
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def lin_to_srgb(c):
    c = np.clip(np.asarray(c, dtype=np.float64), 0, 1)
    return np.where(c <= 0.0031308, c * 12.92, 1.055 * c ** (1 / 2.4) - 0.055)


def hex_rgb(h):
    return np.array([int(h[i:i + 2], 16) for i in (1, 3, 5)]) / 255.0


def load_rules(path=RULES_PATH):
    """data/screens/map3d/map3d_bake.csv as {key: float}; a value that is not a number
    (a "#RRGGBB" colour) stays text."""
    def value(v):
        try:
            return float(v)
        except ValueError:
            return v
    with open(path) as f:
        return {r["key"]: value(r["value"]) for r in csv.DictReader(f)}


def read_loops(path):
    """geography/coasts.csv -> (land loops, lake loops), each a list of (x, y) pack px."""
    land, lakes = [], []
    with open(path) as f:
        for r in csv.DictReader(f):
            pts = [tuple(map(float, p.split())) for p in r["points"].split("|")]
            (land if r["kind"] == "land" else lakes).append(pts)
    return land, lakes


def coverage(land_loops, lake_loops, vw, vh, k, ss=4):
    """Share (0..1) of each vertex's square that is land: the loops filled at
    `ss` samples per vertex each way, lakes cut out, then averaged. Vertex v
    sits at pack px v / k, the centre of its supersampled block."""
    img = Image.new("L", (vw * ss, vh * ss), 0)
    draw = ImageDraw.Draw(img)
    # PIL fills pixel i when the point i (not its centre i + 0.5) is inside,
    # so shift by half a sample less: an edge through a vertex reads 0.5.
    half = ss * 0.5 - 0.5
    for loops, fill in ((land_loops, 255), (lake_loops, 0)):
        for pts in loops:
            if len(pts) >= 3:
                draw.polygon([(x * k * ss + half, y * k * ss + half) for x, y in pts], fill=fill)
    full = np.asarray(img)
    out = np.empty((vh, vw), dtype=np.float32)
    for y0 in range(0, vh, 256):
        y1 = min(y0 + 256, vh)
        blk = full[y0 * ss:y1 * ss].reshape(y1 - y0, ss, vw, ss).astype(np.uint16)
        out[y0:y1] = blk.sum(axis=(1, 3)) / (255.0 * ss * ss)
    return out


def shore_heights(height, cov, sea_y, shore_m):
    """Land (cov 1) at least shore_m over the water plane, sea (cov 0) at
    least shore_m under it. Across the fringe the ground crosses the plane
    at cov 0.5, where the loop is: seaward it ramps down to shore_m under it
    (a drop to the sea's real depth there makes a coarse far mesh LOD cross
    the plane in steps), landward it leaves the plane just as gently and then
    rises to the land's own height ever faster. A high coast that stood up at
    once would meet the water beside its last vertex, not on the loop, and
    draw the grid's own staircase; its foot is a narrow strand instead.
    """
    land = np.maximum(height, sea_y + shore_m)
    sea = np.minimum(height, sea_y - shore_m)
    out = np.where(cov >= 1.0, land, np.where(cov <= 0.0, sea, height))
    up = np.clip(2.0 * cov - 1.0, 0.0, 1.0)
    down = np.clip(1.0 - 2.0 * cov, 0.0, 1.0)
    climb = up ** 3
    rise = up * (1.0 - climb) * shore_m + climb * (land - sea_y)
    fringe = np.where(cov >= 0.5, sea_y + rise, sea_y - down * shore_m)
    return np.where((cov > 0.0) & (cov < 1.0), fringe, out).astype(np.float32)


def sample_bilinear(a, xs, ys):
    """a sampled at fractional (xs, ys), clamped to its edges."""
    out = np.empty(xs.shape)
    _sample(a, xs.ravel(), ys.ravel(), out.reshape(-1))
    return out


@numba.njit(nogil=True, cache=True)
def _sample(a, xs, ys, out):
    h, w = a.shape
    for i in range(len(xs)):
        x, y = float(min(max(xs[i], 0), w - 1)), float(min(max(ys[i], 0), h - 1))
        x0, y0 = min(int(math.floor(x)), w - 2), min(int(math.floor(y)), h - 2)
        fx, fy = x - x0, y - y0
        top = a[y0, x0] * (1 - fx) + a[y0, x0 + 1] * fx
        bot = a[y0 + 1, x0] * (1 - fx) + a[y0 + 1, x0 + 1] * fx
        out[i] = top * (1 - fy) + bot * fy


def sharpen_weights(tw, rules):
    """Outcrops, not blobs: the weights (h, w, NT) normalised per vertex,
    then cliff and scree raised to a power, which narrows their soft edge
    where the grass stays wide. What the cliff loses becomes scree (an
    outcrop fringed by scree), and the soil slope takes the scree's power:
    left alone it overtakes both at the rim and puts a one-vertex brown
    speckle round every outcrop. Works in place and returns tw."""
    tw /= np.maximum(tw.sum(axis=2, keepdims=True), 1e-6)
    cliff = tw[..., CLIFF] ** rules["sharp_cliff"]
    tw[..., ROCKY] += tw[..., CLIFF] - cliff
    tw[..., CLIFF] = cliff
    tw[..., ROCKY] **= rules["sharp_rocky_trail"]
    tw[..., SOIL] **= rules["sharp_rocky_trail"]
    return tw


def blend_byte(w1, w2, dither):
    """Terrain3D's blend (0 base only .. 255 overlay only) from the top two
    weights: the overlay's share (0..0.5) through a smoothstep, so thin
    traces vanish and the crossing is steep, plus dither against banding."""
    r = np.where(w1 + w2 > 0, w2 / np.maximum(w1 + w2, 1e-6), 0.0)
    t = np.clip(r * 2.0 + dither, 0.0, 1.0)
    return np.round(255.0 * 0.5 * t * t * (3.0 - 2.0 * t)).astype(np.uint32)


def taper_gamma():
    """screens/map3d/balance.csv map_river_taper_gamma: a river's taper."""
    return data_index.balance().get("map_river_taper_gamma", 1.4)


def meander(course, amp_v, wave_v, salt, end_v, hold=None, hold_v=0.0):
    """`course` (vertex units) pushed sideways by a slow noise along its
    length — two octaves, `wave_v` and a third of it — up to `amp_v`, tapered
    to nothing over `end_v` at either end so a source, a join and a mouth stay
    where they were (without it rivers run ruler-straight for
    kilometres between the pack's sparse points)."""
    pts = np.asarray(resample_line(course, 1.0), dtype=np.float64)
    if len(pts) < 4 or amp_v <= 0.0:
        return course
    d = np.gradient(pts, axis=0)
    d /= np.maximum(np.hypot(d[:, 0], d[:, 1]), 1e-9)[:, None]
    nrm = np.stack([-d[:, 1], d[:, 0]], axis=1)
    s = np.arange(len(pts), dtype=np.float64)
    rng = np.random.default_rng(SEED + 41 + salt)

    def noise1(wave):
        n = int(len(pts) / wave) + 3
        knots = rng.uniform(-1.0, 1.0, n)
        x = s / wave
        i = np.floor(x).astype(np.int64)
        f = x - i
        f = f * f * (3.0 - 2.0 * f)
        return knots[i] * (1.0 - f) + knots[i + 1] * f
    off = noise1(wave_v) * 0.75 + noise1(wave_v / 3.0) * 0.25
    taper = np.clip(np.minimum(s, s[-1] - s) / max(end_v, 1.0), 0.0, 1.0)
    if hold is not None and len(hold) and hold_v > 0.0:
        # a settlement keeps its river where the pack drew it (its houses,
        # walls and bridge were laid round that line)
        from scipy.spatial import cKDTree
        dist, _ = cKDTree(hold).query(pts)
        taper *= np.clip(dist / hold_v - 1.0, 0.0, 1.0)
    out = pts + nrm * (off * amp_v * taper)[:, None]
    return [tuple(p) for p in out]


def resample_line(pts, step):
    """Points every `step` (same units) along a polyline, ends kept."""
    pts = np.asarray(pts, dtype=np.float64)
    seg = np.hypot(*np.diff(pts, axis=0).T)
    s = np.concatenate([[0.0], np.cumsum(seg)])
    if s[-1] <= 0:
        return pts[:1]
    t = np.append(np.arange(0.0, s[-1], step), s[-1])
    return np.column_stack([np.interp(t, s, pts[:, 0]), np.interp(t, s, pts[:, 1])])


def river_span(cov_along):
    """The slice (start, end) of a course's samples worth drawing: from its
    first land sample (cov >= 0.5) to the first open-sea sample (cov 0)
    past its last land one, so the mouth runs through the fringe into the
    sea but never on across it; None when it never touches land. The pack
    writes a river source -> mouth."""
    on = np.flatnonzero(cov_along >= 0.5)
    if len(on) == 0:
        return None
    end = int(on[-1]) + 1
    while end < len(cov_along) and cov_along[end - 1] > 0.0:
        end += 1
    return int(on[0]), end


def join_point(end_xy, others, max_dist):
    """The nearest point on any of `others` (polylines) to `end_xy`, if it
    lies within max_dist, else None. The pack's tributaries stop 60-290 m
    short of the river they feed; appending this point carries them in."""
    e = np.asarray(end_xy, dtype=np.float64)
    best, best_d = None, max_dist
    for o in others:
        o = np.asarray(o, dtype=np.float64)
        if len(o) == 1:
            a, ab = o, np.zeros((1, 2))
        else:
            a, ab = o[:-1], np.diff(o, axis=0)
        t = np.clip(((e - a) * ab).sum(1) / np.maximum((ab * ab).sum(1), 1e-12), 0.0, 1.0)
        foot = a + ab * t[:, None]
        d = np.hypot(*(foot - e).T)
        i = int(np.argmin(d))
        if d[i] <= best_d:
            best, best_d = foot[i], float(d[i])
    return best


def river_mouth(n, n_mouth, to_sea):
    """0 -> 1 over a course's last n_mouth samples when it ends in the sea
    (it widens x2 and the water shades toward the sea there); an inland end,
    a lake or a confluence, keeps 0 and its taper."""
    if not to_sea:
        return np.zeros(n)
    return np.clip((np.arange(n) - (n - n_mouth)) / n_mouth, 0.0, 1.0)


def join_water(water, start):
    """The water line from sample `start` on (a tributary's joined stretch)
    never rises above the one before: it may meet its river a little over
    that river's water, which the runtime draws over."""
    w = np.array(water, dtype=np.float64)
    if 0 < start < len(w):
        w[start:] = np.minimum.accumulate(w[start - 1:])[1:]
    return w


def river_fade(courses, vw, vh, reach, head_v=0.0, head_share=1.0):
    """0 on every course (vertex-unit polylines, source -> mouth), easing up to
    1 at `reach` vertices (4-neighbour steps, smoothstep): the ridges are
    multiplied by it, so no ridge is thrown across a river's valley for the
    carve to cut a gorge through.
    The first `head_v` vertices of each course hold only `head_share` of the
    reach: a valley starts in a
    narrow notch, never a round bowl cleared round its source."""
    body = Image.new("L", (vw, vh), 0)
    head = Image.new("L", (vw, vh), 0)
    db, dh = ImageDraw.Draw(body), ImageDraw.Draw(head)
    for c in courses:
        pts = [(float(x), float(y)) for x, y in c]
        if len(pts) < 2:
            continue
        if head_v <= 0.0 or head_share >= 1.0:
            db.line(pts, fill=255, width=1)
            continue
        run, split = 0.0, None
        for i in range(1, len(pts)):
            seg = float(np.hypot(pts[i][0] - pts[i - 1][0], pts[i][1] - pts[i - 1][1]))
            if run + seg >= head_v:
                f = (head_v - run) / max(seg, 1e-9)
                at = (pts[i - 1][0] + (pts[i][0] - pts[i - 1][0]) * f,
                      pts[i - 1][1] + (pts[i][1] - pts[i - 1][1]) * f)
                split = (i, at)
                break
            run += seg
        if split is None:
            dh.line(pts, fill=255, width=1)
            continue
        i, at = split
        dh.line(pts[:i] + [at], fill=255, width=1)
        db.line([at] + pts[i:], fill=255, width=1)

    def eased(img, r):
        m = np.asarray(img) > 0
        if not m.any():
            return np.ones((vh, vw), np.float32)
        r = max(int(r), 1)
        t = distance_steps(m, r) / float(r)
        return (t * t * (3.0 - 2.0 * t)).astype(np.float32)
    return np.minimum(eased(body, reach), eased(head, reach * head_share))


def river_bed(ground, depth, drop, floor, restart=None):
    """Bed heights source -> mouth: `depth` under the ground, but always at
    least `drop` below the step before, never under `floor`. With `restart`
    (a mask, True inland) the fall begins afresh where each inland stretch
    begins, and the shore or lake samples before one only follow their own
    ground: a course rising on a lake shore or crossing a lake would
    otherwise hold its whole length down at the water's depth, a trench.
    The last stretch, the mouth, keeps falling into the sea."""
    bed = np.empty(len(ground), dtype=np.float64)
    prev = np.inf
    inland = np.flatnonzero(restart) if restart is not None else []
    last = int(inland[-1]) if len(inland) else -1
    for i, g in enumerate(ground):
        if i <= last and (not restart[i] or (i > 0 and not restart[i - 1])):
            prev = np.inf
        prev = max(min(g - depth, prev - drop), floor)
        bed[i] = prev
    return bed


def river_widths(n, w_mouth, gamma, w_source):
    """n widths growing from w_source to w_mouth as t^gamma."""
    t = np.linspace(0.0, 1.0, n) if n > 1 else np.ones(1)
    return np.maximum(w_mouth * t ** gamma, w_source)


def town_hold(pts, towns, hold_v):
    """Per sample of a course (vertex units): 0 within hold_v of a settlement,
    rising to 1 at twice that — near a town a river keeps the width its
    houses, quays and bridge are laid against (the full estuary would displace
    ~330 houses)."""
    if hold_v <= 0.0 or towns is None or not len(towns):
        return np.ones(len(pts))
    from scipy.spatial import cKDTree
    dist, _ = cKDTree(towns).query(np.asarray(pts, dtype=np.float64))
    return np.clip(dist / hold_v - 1.0, 0.0, 1.0)


def estuary(n, n_est, to_sea, widen, power, wobble=0.0, wave=1.0, salt=0):
    """Each sample's width factor over a true mouth's last n_est samples: 1
    upstream, opening as s^power to 1 + widen at the sea (s 0 -> 1 down the
    stretch) — a funnel, where a river's last stretch would read as a ribbon
    stopped abruptly by the sea. `wobble` swings the
    opening by up to that share with a slow noise every `wave` samples, so
    the funnel's banks wander instead of ruling a wedge. An inland end
    keeps 1."""
    if not to_sea or n_est <= 0 or widen <= 0.0:
        return np.ones(n)
    s = np.clip((np.arange(n) - (n - 1 - n_est)) / float(n_est), 0.0, 1.0)
    swing = np.ones(n)
    if wobble > 0.0:
        rng = np.random.default_rng(SEED + 59 + salt)
        x = np.arange(n) / max(wave, 1.0)
        knots = rng.uniform(-1.0, 1.0, int(x[-1]) + 3)
        i = np.floor(x).astype(np.int64)
        f = x - i
        f = f * f * (3.0 - 2.0 * f)
        swing = 1.0 + wobble * (knots[i] * (1.0 - f) + knots[i + 1] * f)
    return 1.0 + widen * s ** power * swing


def hash01(a, salt=0):
    """A fixed pseudo-random number in [0, 1) per integer in `a` (any shape):
    the same integer always gives the same number — a look, never simulation."""
    return _hash01(np.asarray(a, dtype=np.uint64), np.uint64(salt))


@numba.vectorize([numba.float64(numba.uint64, numba.uint64)], cache=True)
def _hash01(a, salt):
    x = a + salt * np.uint64(0x9E3779B97F4A7C15)   # splitmix64: the wrap-around is the point
    x = (x ^ (x >> np.uint64(30))) * np.uint64(0xBF58476D1CE4E5B9)
    x = (x ^ (x >> np.uint64(27))) * np.uint64(0x94D049BB133111EB)
    x = x ^ (x >> np.uint64(31))
    return float(x >> np.uint64(11)) / 9007199254740992.0   # 1 << 53


def field_cells(xs, ys, cell_v, stretch, angle, centres=False):
    """Strip fields (Voronoi outlines read as cells, not
    fields): rows of long strips, `cell_v` across on average and `stretch`
    times as long as wide, laid in a frame turned by `angle` (per point),
    each row's strips staggered like brickwork and each strip's length
    varied by hash. Returns (field id, the distance to the nearest field
    edge in the same units as xs/ys)."""
    ca, sa = np.cos(angle), np.sin(angle)
    ls = cell_v * np.sqrt(stretch)       # along the strip
    ws = cell_v / np.sqrt(stretch)       # across it
    u = (xs * ca + ys * sa) / ls
    v = (-xs * sa + ys * ca) / ws
    row = np.floor(v).astype(np.int64)
    # each row's strips start at their own offset: no crossroads grid
    uu = u + hash01(row & 0xFFFFFF, 9)
    col = np.floor(uu).astype(np.int64)
    key = (col & 0xFFFFF) | ((row & 0xFFFFF) << 20)
    # a strip's far end moves by up to a third of its length (merged with
    # the next one when it runs short), so the strips are not all one size
    cut = 0.35 + 0.3 * hash01(key, 10)
    fu = uu - col
    far = fu > cut + 0.5
    merged = far & (hash01(key, 11) < 0.5)
    key = np.where(merged, key + 1, key)
    du = np.minimum(fu, 1.0 - fu) * ls
    dv = np.minimum(v - row, 1.0 - (v - row)) * ws
    if not centres:
        return key, np.minimum(du, dv)
    # each field's middle (`centres`: a close decided WHOLE at it) — a merged
    # far end takes the middle of the strip it joined, so one key, one middle
    uc = (col + merged + 0.5 - hash01(row & 0xFFFFFF, 9)) * ls
    vc = (row + 0.5) * ws
    return key, np.minimum(du, dv), uc * ca - vc * sa, uc * sa + vc * ca


FARM_ZONES = ("croft", "arable", "meadow", "pasture", "bare")


def load_fields(path, texture_keys, zones_path=None):
    """The open fields: data/screens/map3d/map3d_farm_zones.csv (each
    focus's reach, croft ring and arable share) with data/screens/map3d/map3d_fields.csv
    (its crops, zone by zone) as {focus: {"reach": m, "croft": m, "arable":
    share, "zones": {zone: [(share, tex, tint, bare_share)]}}}; a crop's
    texture by its bake key (the first layer of that name)."""
    zones_path = zones_path or os.path.join(os.path.dirname(path), "map3d_farm_zones.csv")
    out = {}
    with open(zones_path) as f:
        for r in csv.DictReader(f):
            out[r["focus"]] = {"reach": float(r["reach_m"]), "croft": float(r["croft_m"]),
                               "arable": float(r["arable_share"]), "zones": {z: [] for z in FARM_ZONES}}
    with open(path) as f:
        for r in csv.DictReader(f):
            if r["focus"] not in out:
                raise ValueError("map3d_fields.csv: focus %r has no row in map3d_farm_zones.csv" % r["focus"])
            if r["zone"] not in FARM_ZONES:
                raise ValueError("map3d_fields.csv: unknown zone %r" % r["zone"])
            out[r["focus"]]["zones"][r["zone"]].append(
                (float(r["share"]), texture_keys.index(r["texture"]),
                 srgb_to_lin(hex_rgb(r["tint"])), float(r["bare_share"] or 0)))
    return out


def jitter_cells(xs, ys, cell, salt=0):
    """A jittered-grid Voronoi of `cell` (units of xs/ys): for each point the
    id of its nearest seed, that seed's position, and the distance to the
    cell's edge (half the gap between the nearest and second-nearest seed).
    The FURLONGS of the open fields: blocks of a few hundred metres, each one
    whole (one crop, one strip direction)."""
    best = np.zeros(xs.shape, dtype=np.int64)
    bx, by, edge = np.empty(xs.shape), np.empty(xs.shape), np.empty(xs.shape)
    _nearest_seed(xs, ys, float(cell), salt, best, bx, by, edge)
    return best, bx, by, edge


@numba.njit(nogil=True, cache=True)
def _nearest_seed(xs, ys, cell, salt, best, bx, by, edge):
    for i in range(xs.shape[0]):
        for j in range(xs.shape[1]):
            x, y = xs[i, j], ys[i, j]
            fx, fy = int(math.floor(x / cell)), int(math.floor(y / cell))
            d1 = d2 = np.inf
            for gy in range(fy - 1, fy + 2):
                for gx in range(fx - 1, fx + 2):
                    key = (gx & 0xFFFFFF) | ((gy & 0xFFFFFF) << 24)
                    sx = (gx + 0.15 + 0.7 * _hash01(np.uint64(key), np.uint64(30 + salt))) * cell
                    sy = (gy + 0.15 + 0.7 * _hash01(np.uint64(key), np.uint64(31 + salt))) * cell
                    d = math.hypot(x - sx, y - sy)
                    if d < d1:
                        d1, d2 = d, d1
                        best[i, j], bx[i, j], by[i, j] = key, sx, sy
                    else:
                        d2 = min(d2, d)
            edge[i, j] = 0.5 * (d2 - d1)


def grass_interior(tt, hollow, knoll, wear, cloud, rules, broad=None):
    """The inside of a grass field (one even tint makes the
    pale meadows and pastures read flat): `tt` (n x 3, the field's linear
    tint multiplier) answered by its ground, every term only DARKENING or
    turning a channel down (richer than true, never lighter) —
    `hollow` (0..1: low or wet ground) darker and greener, `knoll` (0..1: a
    rise) warmer, `wear` (0..1: grazed hard by the village) browner, and
    `cloud` (0..1: a field-scale noise) a soft dark cloud, and `broad`
    (0..1, 0.5 neutral: a noise of several fields' size) lusher below the
    middle (red and blue down) and drier above it (blue down) — the
    variety that still reads at the opening zoom. Returns a new array."""
    out = np.array(tt, dtype=np.float32, copy=True)
    h, k, w, c = (np.asarray(a, dtype=np.float32)[..., None] for a in (hollow, knoll, wear, cloud))
    out *= 1.0 - rules["grass_hollow"] * h
    out *= 1.0 - rules["grass_hollow_green"] * h * np.array([1.0, 0.0, 1.0], np.float32)
    out *= 1.0 - rules["grass_knoll"] * k * np.array([0.0, 0.3, 1.0], np.float32)
    out *= 1.0 - rules["grass_wear"] * w * np.array([0.2, 0.6, 1.0], np.float32)
    out *= 1.0 - rules["grass_cloud"] * c
    if broad is not None:
        d = (np.asarray(broad, dtype=np.float32)[..., None] - 0.5) * 2.0
        out *= 1.0 - rules["grass_broad"] * np.maximum(-d, 0.0) * np.array([0.8, 0.0, 1.0], np.float32)
        out *= 1.0 - rules["grass_broad"] * np.maximum(d, 0.0) * np.array([0.0, 0.25, 1.0], np.float32)
    return out


def pick_crop(h, crops):
    """The crop a field with hash `h` (0..1) sows: by the crops' shares."""
    total = sum(c[0] for c in crops)
    idx = np.zeros(np.shape(h), dtype=np.int64)
    edge = 0.0
    for i, c in enumerate(crops[:-1]):
        edge += c[0] / total
        idx = np.where(np.asarray(h) >= edge, i + 1, idx)
    return idx


FIELD_MAP_STEP = 2   # vertices per field-map texel (40 m)


def field_map(ftint, fangle, step=FIELD_MAP_STEP):
    """The terrain shader's field map, RGBA8 at one texel per `step`
    vertices: RGB the fields' own colour multiplier (1 = no field, raw
    bytes, not sRGB), A a field's strip direction as a share of a half turn.
    The colour is averaged over the texel; the direction is sampled, not
    averaged — an average across two estates' directions is neither."""
    h, w = fangle.shape
    hh, ww = h // step, w // step
    rgb = ftint[:hh * step, :ww * step].astype(np.float32).reshape(hh, step, ww, step, 3).mean(axis=(1, 3))
    out = np.empty((hh, ww, 4), dtype=np.uint8)
    out[..., :3] = np.round(np.clip(rgb, 0, 1) * 255).astype(np.uint8)
    out[..., 3] = np.round(np.clip(fangle[:hh * step:step, :ww * step:step].astype(np.float32), 0, 1) * 255).astype(np.uint8)
    return out


def house_types(path=None):
    """data/screens/map3d/map3d_houses.csv as the house bake reads it: each type's role,
    weight, footprint, measured rectangle, least group and — for a landmark
    that stands in true proportion (the palaces) — its own
    `landmark_height_scale` ("" takes house_height_max)."""
    types = {}
    with open(path or os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv")) as f:
        for r in csv.DictReader(f):
            types[r["type"]] = {"role": r["role"], "weight": float(r["weight"]),
                                "footprint_m": float(r["footprint_m"]),
                                # measured off the built mesh: the packer
                                # reserves the building's real rectangle, not
                                # a square of its long side
                                "width_m": float(r.get("width_m") or 0.0),
                                "depth_m": float(r.get("depth_m") or 0.0),
                                "min_group": r["min_group"],
                                "wall": r.get("wall") or "", "roof": r.get("roof") or "",
                                "height_m": float(r.get("height_m") or 0.0),
                                "landmark_height_scale": r.get("landmark_height_scale", "") or "",
                                "stretch": float(r.get("stretch") or 0.0)}   # the type's own width stretch
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_quarters.csv")) as f:
        for r in csv.DictReader(f):   # where a house or barn stands, and how often
            types[r["type"]]["in"] = {q: float(v) for q, v in r.items() if q not in ("type", "notes")}
    return types


def near_groups(points, reach):
    """`points` (n x 2) in groups, as lists of their indices in order: two whose
    `reach`es meet, and any that a chain of such pairs joins, share one."""
    points, reach = np.asarray(points, np.float64).reshape(-1, 2), np.asarray(reach, np.float64)
    head = np.arange(len(points))
    for i, (p, r) in enumerate(zip(points, reach)):
        met = np.flatnonzero(np.hypot(*(points[:i + 1] - p).T) <= reach[:i + 1] + r)
        heads = np.unique(head[met])
        head[np.isin(head, heads)] = heads[0]
    return [np.flatnonzero(head == h).tolist() for h in np.unique(head)]


_shared = {}   # in a process that lays settlements out: lay_out's arguments that all of them share


def _open_shared(folder):
    with open(os.path.join(folder, "rest.pickle"), "rb") as f:
        _shared.update(pickle.load(f))
    for name in ("land", "height"):
        _shared[name] = np.load(os.path.join(folder, name + ".npy"), mmap_mode="r")


def _lay_group(group):
    """Each settlement of `group` in order: (its rows of houses, its wall's
    rows, its streets' rows, the ground its houses took)."""
    c = _shared
    out = []
    for b, x, z in group:
        near = c["ground"].at(x, z)
        before = near.count(taken_ground.BUILDING)
        plan = bake_streets.place(b, c["rules"], c["types"], c["land"], c["height"], c["k"], c["vw"], c["vh"], near)
        out.append((plan.rows, plan.wall, bake_streets.street_rows(plan), near.shapes_from(taken_ground.BUILDING, before)))
    return out


def lay_out(towns, spots, reach, jobs, ground, land, height, **rest):
    """The houses and walls of `towns` ([(burg's row, world x, z)]) as _lay_group gives them, in the same order, by `jobs` processes.
    Towns whose `reach` (metres round `spots`) meet may take each other's
    ground, so one process lays them, in order; the rest cannot tell, so the
    result is the same whatever the number of processes. `ground` itself is
    left as it was."""
    groups = sorted(near_groups(spots, reach), key=len, reverse=True)
    out = [None] * len(towns)
    with tempfile.TemporaryDirectory() as folder:
        for name, a in (("land", land), ("height", height)):
            np.save(os.path.join(folder, name + ".npy"), a)
        with open(os.path.join(folder, "rest.pickle"), "wb") as f:
            pickle.dump(dict(rest, ground=ground), f)
        work = [[towns[i] for i in g] for g in groups]
        if jobs > 1:
            with multiprocessing.Pool(jobs, _open_shared, (folder,)) as pool:
                done = pool.map(_lay_group, work, chunksize=1)
        else:
            _open_shared(folder)
            done = [_lay_group(w) for w in work]
            _shared.clear()
    for g, laid in zip(groups, done):
        for i, one in zip(g, laid):
            out[i] = one
    return out


def quay_banks(burgs, reaches, laid_out, lay, ground, height, rivers, origin, rules, types, terraces):
    """The towns' stone quays ({settlement's index: bake_quays.quays' stages}, world metres). A quay
    runs where a town meets the water, which only a laid town tells, and the town then stands on
    the ground raised behind it and off its walk: so `lay` lays those towns, and what shares their
    ground, a second time (into `laid_out`), and the quays are drawn before that town. `height`
    and `ground` take the raised ground and the walks. `terraces` levels the ground under the
    landmarks; it comes before the quays' last word, or a church's terrace would bury a walk."""
    wall_m, first = float(types["wall"]["footprint_m"]), {}

    def stages_of(i, water):
        _b, x, z, _r = burgs[i]
        rows = [dict(r, x_m=x + r["x_m"], z_m=z + r["z_m"]) for part in laid_out[i][:2] for r in part]
        water = water or bake_quays.town_water(rows, height, origin, VERTEX_M, rivers, rules)
        return water, bake_quays.quays(rows, water, rules, wall_m)
    for i, (b, *_at) in enumerate(burgs):
        if b["group"] in bake_quays.GROUPS and laid_out[i][0]:
            water, stages = stages_of(i, None)
            if stages:
                first[i] = (water, stages)
    before, boxes = height.copy(), []
    for water, stages in first.values():
        boxes.append(bake_quays.raise_ground(height, origin, VERTEX_M, stages, water, rules))
        bake_quays.keep_walk(ground, stages)
    again = [i for g in near_groups([b[1:3] for b in burgs], reaches) if any(i in first for i in g) for i in g]
    if again:
        for i, one in zip(again, lay(again)):
            laid_out[i] = one
    for y0, y1, x0, x1 in boxes:
        height[y0:y1, x0:x1] = before[y0:y1, x0:x1]
    terraces()
    out = {}
    for i, (water, _stages) in first.items():
        stages = stages_of(i, water)[1]
        if stages:
            bake_quays.raise_ground(height, origin, VERTEX_M, stages, water, rules)
            bake_quays.keep_walk(ground, stages)
            # where the second town's quay runs on past the first's, a house may stand in its way
            _b, x, z, _r = burgs[i]
            laid_out[i] = (bake_quays.off_walk(laid_out[i][0], stages, x, z, types),) + tuple(laid_out[i][1:])
            out[i] = stages
    print("bake_world: %d quays in %d towns" % (sum(len(s) for s in out.values()), len(out)))
    return out


def home_realm(MAP):
    """The kingdom the pack gives the player (realm_bindings.csv)."""
    with open(os.path.join(ROOT, "data", "maps", MAP, "realm_bindings.csv")) as f:
        return next(r["kingdom_code"] for r in csv.DictReader(f) if r["slot"] == "player_realm")


def settle(rules, MAP, has_cell, lives_on, land, height, wet, k, vw, vh, pw, ph, origin, fray_n, rivers, jobs=1):
    """The settlements of the map, laid on the taken ground (taken_ground.py)
    its roads and `rivers` (rivers.json's) begin: the ground under each is eased
    in `height`, then its streets, houses and wall are laid and its piers.
    `lives_on` (pack x, y) -> {chief good: manors round there}. Returns ([(burg's
    row, its middle's vertex x, y)], the rows of houses.csv, the rows of
    streets.csv and of quays.csv, the vertices from each middle to its last building (0: none),
    the trodden ground's mask, the taken ground)."""
    def stamp_foot(foot, cx, cy, r):
        reach = r * (1.0 + rules["footprint_edge_noise"]) + 2
        x0, x1 = max(int(cx - reach), 0), min(int(cx + reach) + 1, vw)
        y0, y1 = max(int(cy - reach), 0), min(int(cy + reach) + 1, vh)
        if x0 >= x1 or y0 >= y1:
            return
        yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32)
        d = np.hypot(xx - cx, yy - cy) / max(r, 1e-6)
        edge = 1.0 + rules["footprint_edge_noise"] * (2.0 * fray_n[y0:y1, x0:x1] - 1.0)
        # the built ground thins outward over footprint_fade of its
        # radius: no disc, no rim (nothing ends on a hard cut)
        mf = np.clip((edge - d) / rules["footprint_fade"], 0, 1) ** 1.5 * land[y0:y1, x0:x1]
        foot[y0:y1, x0:x1] = np.maximum(foot[y0:y1, x0:x1], mf)

    types = house_types()
    # what is taken before anything is built: the drawn roads and the rivers
    ground = taken_ground.TakenGround()
    taken_ground.add_ways(ground, taken_ground.drawn_routes(
        os.path.join(ROOT, "data", "maps", MAP, "geography", "routes.csv"), origin, M_PER_PX,
        data_index.balance()), rivers)
    # world_cell_index.png is the GAME's own land test (MapManors.cell_at,
    # what test_no_house_stands_in_the_sea checks against): a pack-px raster,
    # coarser than this bake's own fine coastline coverage (`land`). A house
    # must stand on land in BOTH, or a port's quay -- where the burg's own
    # (x, y) can sit on a "no cell" pack pixel a metre or two off true land
    # -- reads as land here and sea there. `land` itself (the fine mask that
    # `foot`/the fields already used above) is left untouched, so the
    # patchwork's own percentages do not move; this stricter mask is only
    # for placing houses.
    pxi_g = np.clip((np.arange(vw) / k).astype(np.int64), 0, pw - 1)
    pyi_g = np.clip((np.arange(vh) / k).astype(np.int64), 0, ph - 1)
    land_gate = land & has_cell[pyi_g][:, pxi_g]
    # open water by BOTH tests: a pier's head must stand where the game's
    # cell index is sea too
    open_water = ~(land.astype(bool) | has_cell[pyi_g][:, pxi_g])
    del pxi_g, pyi_g
    # each settlement stands on a shelf of eased ground, and there on its streets
    burgs, moved = [], []
    line = bake_streets.river_line(rivers, origin)
    places = bake_streets.load_places(os.path.join(ROOT, "data", "screens", "map3d", "map3d_places.csv"))
    with open(os.path.join(ROOT, "data", "maps", MAP, "political", "burgs.csv")) as f:
        table = [dict(b) for b in csv.DictReader(f)]
        peoples = sorted({b["culture_code"] for b in table})
        great = bake_streets.minsters(table, home_realm(MAP))
        for b in table:
            b["people"] = peoples.index(b["culture_code"])
            b["population"] = float(b["population"] or 0)
            at = bake_houses._height_at(height, float(b["x"]) * k, float(b["y"]) * k, vw, vh)
            b["place"] = places[bake_streets.place_of(b, at, lives_on(float(b["x"]), float(b["y"])), rules)]
            reach = bake_streets.reach_m(b, rules)
            moved.append(bake_streets.ease_ground(b, rules, land_gate, height, k, 0.9 * reach, wet, line))
            b["minster"] = b["burg_code"] in great
            burgs.append((b, origin[0] + float(b["x"]) * M_PER_PX, origin[1] + float(b["y"]) * M_PER_PX, reach))
    print("bake_world: the ground under the settlements cut or filled by %.0f m at the median, %.0f m at the 90th percentile, %.0f m at most"
          % tuple(np.percentile(moved, [50, 90, 100])))
    # after the shelves, which are fitted to the valleys as they were carved
    inland = box(land.astype(np.float32), int(round(rules["coast_ramp_m"] / VERTEX_M))) > 0.999
    landform.dry_land(height, land, inland, line, rules)
    half_wall = 2.0 * float(rules["wall_clear_m"]) + 40.0
    # A river is water too, and `land_gate` is the coast's mask alone: a house keeps
    # house_shore_min_m from the sea, and only house_river_clear_m (by the taken
    # ground) from the river its town stands on.
    reaches = [max(1.35 * r, r + rules["street_suburb_m"]) + half_wall + (rules["castle_reach_m"] if bake_castles.wants(b) else 0.0)
               for b, *_at, r in burgs]
    for b, *_at in burgs:
        b["cliff_castle"] = bake_houses.takes_cliff(b, rules=rules, land=land_gate, height=height, k=k, vw=vw, vh=vh, sea_y=rules["sea_y_m"],
                                                    water=open_water, types=types, sea_cells=~has_cell)
    print("bake_world: the castle is a cliff harbour at", ", ".join(b["burg_code"] for b, *_at in burgs if b["cliff_castle"]) or "no port")

    def lay(which):
        return lay_out([burgs[i][:3] for i in which], [burgs[i][1:3] for i in which], [reaches[i] for i in which], jobs,
                       ground, land_gate, height, rules=rules, types=types, k=k, vw=vw, vh=vh)

    def terraces():
        for (b, *_at), (rows, *_rest) in zip(burgs, laid_out):
            for r in rows:
                if types[r["type"]]["role"] == "landmark":   # on a level terrace, not on a tower of its own footing
                    bake_houses.level_pad(height, float(b["x"]) * k + r["x_m"] / VERTEX_M, float(b["y"]) * k + r["z_m"] / VERTEX_M,
                                          bake_houses.half_extents(types[r["type"]]), r["yaw_deg"], rules, land=land, wet=wet)
        # a church's terrace runs out under the castle beside it: its court is levelled after
        of_court = dict(rules, house_plaza_m=rules["castle_level_margin_m"], house_pad_blend_m=rules["castle_level_blend_m"])
        for (b, *_at), (rows, *_rest) in zip(burgs, laid_out):
            found = bake_castles.court(rows, types)
            if found:
                x, z, half, yaw = found
                bake_houses.level_pad(height, float(b["x"]) * k + x / VERTEX_M, float(b["y"]) * k + z / VERTEX_M, half, yaw, of_court,
                                      land=land, wet=wet)
    laid_out = lay(range(len(burgs)))
    banks = quay_banks(burgs, reaches, laid_out, lay, ground, height, rivers, origin, rules, types, terraces)
    house_rows, streets, middles, quay_rows = [], [], [], []
    foot = np.zeros((vh, vw), dtype=np.float32)        # the trodden ground round the buildings
    built_r = np.zeros(len(burgs), dtype=np.float32)   # vertices from a settlement's middle to its last building (0: none)
    for bi, ((b, x, z, _reach), (rows, wall, ways, shapes)) in enumerate(zip(burgs, laid_out)):
        near = ground.at(x, z)
        near.add_shapes(taken_ground.BUILDING, shapes)
        bx, by = float(b["x"]) * k, float(b["y"]) * k
        cx, cy = bx, by
        if rows:
            xs, zs = [r["x_m"] for r in rows], [r["z_m"] for r in rows]
            cx, cy = bx + 0.5 * (min(xs) + max(xs)) / VERTEX_M, by + 0.5 * (min(zs) + max(zs)) / VERTEX_M
            built_r[bi] = max(math.hypot(bx + r["x_m"] / VERTEX_M - cx, by + r["z_m"] / VERTEX_M - cy) for r in rows) + 1.0
            for r in rows:
                stamp_foot(foot, bx + r["x_m"] / VERTEX_M, by + r["z_m"] / VERTEX_M,
                           (math.hypot(*taken_ground.drawn_half(r, types)) + rules["street_yard_m"]) / VERTEX_M)
            if wall:   # inside the wall it is yards, lanes and trodden earth
                # by their bearing from the middle of what they stand round: the town, or its castle alone
                mx, my = (cx, cy) if "walls" in b["features"].split("|") else \
                    (bx + statistics.fmean(q["x_m"] for q in wall) / VERTEX_M, by + statistics.fmean(q["z_m"] for q in wall) / VERTEX_M)
                ring = sorted(((q["x_m"], q["z_m"]) for q in wall), key=lambda p: math.atan2(
                    by + p[1] / VERTEX_M - my, bx + p[0] / VERTEX_M - mx))
                ox, oy, n = int(bx) - 60, int(by) - 60, 120
                yard = Image.new("L", (4 * n, 4 * n), 0)
                ImageDraw.Draw(yard).polygon([(4 * (bx + px / VERTEX_M - ox), 4 * (by + pz / VERTEX_M - oy)) for px, pz in ring], fill=255)
                yard = np.asarray(yard.resize((n, n), Image.BOX), np.float32) / 255.0 * rules["street_yard_ground"]
                y0, y1, x0, x1 = max(oy, 0), min(oy + n, vh), max(ox, 0), min(ox + n, vw)
                foot[y0:y1, x0:x1] = np.maximum(foot[y0:y1, x0:x1], yard[y0 - oy:y1 - oy, x0 - ox:x1 - ox])
            stages = banks.get(bi, [])
            for _top, line in stages:   # the walk's own strip is trodden, and no wood stands on it
                for a, c in zip(line[:-1], line[1:]):
                    n = max(int(math.hypot(*(c - a)[:2]) / VERTEX_M * 2.0), 1)
                    for q in np.linspace(a, c, n + 1):
                        stamp_foot(foot, bx + (q[0] - x) / VERTEX_M, by + (q[1] - z) / VERTEX_M, bake_quays.WALK_M * 2.0 / VERTEX_M)
            # a port's pier and ships, laid round the houses that just got placed
            laid = bake_houses.harbour(b, rows, rules, land_gate, height, k, vw, vh, rules["sea_y_m"],
                                       water=open_water, types=types, sea_cells=~has_cell, taken=near,
                                       quays=[(top, line - (x, z, 0.0)) for top, line in stages])
            quays = bake_quays.table(b["burg_code"], stages, [bake_houses.pier_foot(r, types, x, z) for r in laid if r["type"] == "pier"], x, z, rules)
            quay_rows.extend(quays)
            rows = bake_houses.clear_under(rows + wall, laid, types, rules)
            rows += bake_works.cranes(b, quays, rows, rules, types)
            for r in laid:
                taken_ground.add_building(near, r, types)
        middles.append((b, cx, cy))
        for r in rows:
            r["x_m"], r["z_m"] = x + r["x_m"], z + r["z_m"]
        house_rows.extend(rows)
        streets.extend(ways)
    # the watermills come before the fields, which are sown round them
    places = [(b, x, z) for b, x, z, _reach in burgs]
    bake_works.add_streets(ground, streets, {b["burg_code"]: (x, z) for b, x, z in places})
    mills, lanes = bake_works.lay_watermills(places, bake_works.by_code(house_rows), rivers, rules, types,
                                             bake_works.Country(height, land_gate, None, origin, ground))
    for r in mills:
        stamp_foot(foot, (r["x_m"] - origin[0]) / VERTEX_M, (r["z_m"] - origin[1]) / VERTEX_M,
                   (math.hypot(*taken_ground.drawn_half(r, types)) + rules["street_yard_m"]) / VERTEX_M)
    print("bake_world: %d of %d watermills have a lane" % (len(lanes), len(mills)))
    house_rows.extend(mills)
    streets.extend(lanes)
    return middles, house_rows, streets, quay_rows, built_r, foot, ground


def sow_patchwork(tw, rules, MAP, OUT, PACK, has_cell, cell_id, land, height, hn, t_rock,
                  beach, wet, k, vw, vh, pw, ph, origin, rivers, jobs=1):
    """Village footprints, the fields round them, each manor's own shade
    and the houses that stand on that built ground. Adds the fields' and footprints' grounds to `tw` in
    place and returns the colour map's multiplier per vertex (vh, vw, 3, in
    linear light), the terrain shader's field map, the houses of every
    settlement and the walls the open ones would have in world metres (`origin` is the world position of pack px
    (0,0), the same pair `main()` writes into world.json as `pack_origin`).
    Its own random stream, so the rest of the look is unchanged."""
    prng = np.random.default_rng(SEED + 1)
    fields = load_fields(os.path.join(ROOT, "data", "screens", "map3d", "map3d_fields.csv"), TEXTURE_KEYS)
    focus_keys = sorted(fields)
    other = focus_keys.index("*")
    max_cell = int(cell_id.max()) + 1
    cell_focus = np.full(max_cell, other, dtype=np.int64)
    land_csv = os.path.join(OUT, "manor_land.csv")
    if os.path.exists(land_csv):
        with open(land_csv) as f:
            for r in csv.DictReader(f):
                c = int(r["cell_id"])
                if c < max_cell:
                    cell_focus[c] = focus_keys.index(r["focus"]) if r["focus"] in fields else other
    else:
        print("bake_world: no manor_land.csv (tools/map3d/export_manor_land.gd) — every manor sown as '*'")
    reach_of = np.array([fields[f]["reach"] for f in focus_keys], dtype=np.float32)
    croft_of = np.array([fields[f]["croft"] for f in focus_keys], dtype=np.float32)
    arable_of = np.array([fields[f]["arable"] for f in focus_keys], dtype=np.float32)
    edge_n = value_noise(prng, vw, vh, rules["field_edge_noise_m"] / VERTEX_M)
    block_n = value_noise(prng, vw, vh, rules["footprint_block_m"] / VERTEX_M)
    fray_n = value_noise(prng, vw, vh, 3.0 * rules["footprint_block_m"] / VERTEX_M)
    # the fields' own warp (straight Voronoi edges and
    # ruled hedges read as polygons): the layout is sampled through a noise
    # displacement, so the hedges wander like a real field's
    warp_v = rules["field_warp_m"] / VERTEX_M
    warp_x = (2.0 * value_noise(prng, vw, vh, rules["field_warp_wave_m"] / VERTEX_M) - 1.0) * warp_v
    warp_y = (2.0 * value_noise(prng, vw, vh, rules["field_warp_wave_m"] / VERTEX_M) - 1.0) * warp_v
    grain_n = value_noise(prng, vw, vh, rules["field_grain_m"] / VERTEX_M)
    snow = np.clip((hn - rules["snow_line_lo"]) / max(rules["snow_line_hi"] - rules["snow_line_lo"], 1e-6), 0, 1)

    def lives_on(x, y):
        """{chief good: manors} round a point of the pack."""
        r = max(int(rules["street_lives_on_m"] / M_PER_PX), 1)
        part = (slice(max(int(y) - r, 0), int(y) + r + 1), slice(max(int(x) - r, 0), int(x) + r + 1))
        cells = np.unique(cell_id[part][has_cell[part]])
        kinds, n = np.unique(cell_focus[cells[cell_focus[cells] != other]], return_counts=True)
        return {focus_keys[i]: int(c) for i, c in zip(kinds, n)}

    # the settlements first: fields never cover the houses
    burgs, house_rows, streets, quay_rows, built_r, foot, ground = settle(
        rules, MAP, has_cell, lives_on, land, height, wet, k, vw, vh, pw, ph, origin, fray_n, rivers, jobs)
    del fray_n

    tint = np.ones((vh, vw, 3), dtype=np.float32)
    # the field-only part of the tint, and each furlong's strip direction
    # (0..1 of a half turn): the terrain shader's field map (furrows and
    # strips up close, the crops' colour eased back far out)
    ftint = np.ones((vh, vw, 3), dtype=np.float16)
    fangle = np.zeros((vh, vw), dtype=np.float16)
    farm = np.zeros((vh, vw), dtype=np.float32)
    crop = np.zeros((vh, vw), dtype=np.int8)
    # the settled ground round each village, so the fields read round the
    # towns and not scattered in the woods: crofts, arable
    # and meadow open, the common pasture partly — bake_trees thins the woods by it
    settled = np.zeros((vh, vw), dtype=np.float32)
    reach = np.zeros((vh, vw), dtype=np.float32)    # within a village's reach at all
    # each field's distance (m) to its own edge, at the vertices: the shader
    # draws the balks and hedges along it, smooth where the ground's own
    # texture change can only step from vertex to vertex
    edge_in = np.full((vh, vw), -1.0, dtype=np.float32)   # metres to a field's edge inside it, -1 outside
    edge_id = np.zeros((vh, vw), dtype=np.uint8)          # each field's own id byte (1..255), 0 outside
    edge_ang = np.zeros((vh, vw), dtype=np.uint8)         # a sown field's strip direction (1..255), 0 unsown
    # each vertex's HEDGE RANK: a hedge
    # stands where two ranks meet, never between two furlongs of one rank
    hrank = np.zeros((vh, vw), dtype=np.uint8)
    # THE OPEN FIELDS. Each
    # vertex belongs to its NEAREST settlement (a Voronoi of their centres,
    # cut at a coarse step and read back), and lies in one of its zones:
    # the crofts behind the houses, the arable — two or three great fields
    # in rotation, split into furlongs, each furlong whole (one crop, one
    # strip direction, decided at its SEED so no furlong is cut in two) — the
    # meadow on wet ground, the common pasture to the edge of reach.
    nb = len(burgs)
    bcx = np.array([c[1] for c in burgs], dtype=np.float64)
    bcy = np.array([c[2] for c in burgs], dtype=np.float64)
    step = 4
    seedmask = np.ones(((vh + step - 1) // step, (vw + step - 1) // step), dtype=bool)
    gix = np.clip((bcx / step).astype(np.int64), 0, seedmask.shape[1] - 1)
    giy = np.clip((bcy / step).astype(np.int64), 0, seedmask.shape[0] - 1)
    owner = np.full(seedmask.shape, -1, dtype=np.int64)
    seedmask[giy, gix] = False
    owner[giy, gix] = np.arange(nb)
    from scipy import ndimage
    _, (iy, ix) = ndimage.distance_transform_edt(seedmask, return_indices=True)
    near_burg = owner[iy, ix].astype(np.int32)
    del seedmask, owner, iy, ix
    meadow_n = np.clip(box(wet.astype(np.float32), int(rules["meadow_reach_m"] / VERTEX_M))
                       * rules["meadow_gain"], 0, 1)
    great_warp = rules["great_warp_m"] / VERTEX_M
    gwx = (2.0 * value_noise(prng, vw, vh, rules["great_warp_wave_m"] / VERTEX_M) - 1.0) * great_warp
    gwy = (2.0 * value_noise(prng, vw, vh, rules["great_warp_wave_m"] / VERTEX_M) - 1.0) * great_warp
    fray2 = value_noise(prng, vw, vh, rules["croft_edge_wave_m"] / VERTEX_M)
    furlong_v = rules["furlong_m"] / VERTEX_M
    croft_v = rules["croft_close_m"] / VERTEX_M
    # the grass fields' insides: the ground's own hollows and rises
    # against its mean over grass_relief_m, and two field-scale clouds mixed
    # per field — their own stream, so the rest of the look is unchanged
    grng = np.random.default_rng(SEED + 9)
    g_rel = height.astype(np.float32) - box(height.astype(np.float32), int(rules["grass_relief_m"] / VERTEX_M))
    g_cloud_a = value_noise(grng, vw, vh, rules["grass_cloud_m"] / VERTEX_M)
    g_cloud_b = value_noise(grng, vw, vh, rules["grass_cloud_m"] * 0.7 / VERTEX_M)
    g_broad = value_noise(grng, vw, vh, rules["grass_broad_m"] / VERTEX_M)
    zone_rows = [{z: fields[f]["zones"][z] for z in FARM_ZONES} for f in focus_keys]

    def great_field(px, py, b, nrot, reach_v):
        """Which great field of settlement `b` the point (px, py) lies in: the
        Voronoi of `nrot` seeds set round it at half its reach, each turned
        by its own hash — the fields' shapes vary village to village."""
        best = np.full(px.shape, np.inf)
        g = np.zeros(px.shape, dtype=np.int64)
        off = hash01(b, 21) * 2.0 * np.pi
        for j in range(3):
            a = off + j * 2.0 * np.pi / np.maximum(nrot, 1) + (hash01(b * 8 + j, 22) - 0.5) * 0.8
            rr = reach_v * (0.4 + 0.25 * hash01(b * 8 + j, 23))
            d = np.hypot(px - (bcx[b] + rr * np.cos(a)), py - (bcy[b] + rr * np.sin(a)))
            d = np.where(j < nrot, d, np.inf)
            closer = d < best
            best = np.where(closer, d, best)
            g = np.where(closer, j, g)
        return g

    def sow(y0):
        """The fields of the vertices' rows from y0 on, 256 of them."""
        y1 = min(y0 + 256, vh)
        ys, xs = np.mgrid[y0:y1, 0:vw].astype(np.float64)
        pxi = np.clip((xs / k).astype(np.int64), 0, pw - 1)
        pyi = np.clip((ys / k).astype(np.int64), 0, ph - 1)
        cid = np.where(has_cell[pyi, pxi], cell_id[pyi, pxi], -1)
        cz = np.maximum(cid, 0)
        fi = cell_focus[cz]
        bid = near_burg[(ys / step).astype(np.int64), (xs / step).astype(np.int64)].astype(np.int64)
        if nb == 0:
            bid = np.zeros_like(bid)
        reach_v = reach_of[fi] / VERTEX_M * (1.0 + rules["field_edge_noise"] * (2.0 * edge_n[y0:y1] - 1.0))
        r_v = np.hypot(xs - bcx[bid], ys - bcy[bid]) if nb else np.full(xs.shape, np.inf)
        # what may be farmed at all: land, not steep, snowed, shore or built on
        ok = ((land[y0:y1] & (cid >= 0)) * np.clip(1.0 - t_rock[y0:y1] / rules["field_slope_max"], 0, 1)
              * (1.0 - snow[y0:y1]) * (1.0 - np.clip(2.0 * beach[y0:y1], 0, 1)) * (1.0 - foot[y0:y1]))
        within = np.clip((reach_v - r_v) / (0.2 * reach_v), 0, 1)
        # the furlongs, through the hedges' own warp
        wxs, wys = xs + warp_x[y0:y1], ys + warp_y[y0:y1]
        fid, fsx, fsy, fedge = jitter_cells(wxs, wys, furlong_v)
        # each furlong decided at its seed: in the arable or not, which great field
        seed_r = np.hypot(fsx - bcx[bid], fsy - bcy[bid]) if nb else np.full(xs.shape, np.inf)
        sxi = np.clip(fsx.astype(np.int64), 0, vw - 1)
        syi = np.clip(fsy.astype(np.int64), 0, vh - 1)
        seed_reach = reach_of[fi] / VERTEX_M * (1.0 + rules["field_edge_noise"] * (2.0 * edge_n[syi, sxi] - 1.0))
        # croft closes: small hedged plots behind the houses, each decided
        # WHOLE at its middle (a croft
        # cut at a radius draws its hedge as a circle round every village); the
        # crofts' reach frays like the farmland's: never a ring round the village
        cfid, cedge, ccx, ccy = field_cells(wxs, wys, croft_v, 1.3, hash01(bid, 27) * np.pi, centres=True)
        cxi = np.clip(ccx.astype(np.int64), 0, vw - 1)
        cyi = np.clip(ccy.astype(np.int64), 0, vh - 1)
        croft_r = built_r[bid] + croft_of[fi] / VERTEX_M * (1.0 + rules["croft_edge_noise"] * (2.0 * fray2[cyi, cxi] - 1.0))
        in_croft = np.hypot(ccx - bcx[bid], ccy - bcy[bid]) <= croft_r if nb else np.zeros(xs.shape, bool)
        arable = (seed_r < seed_reach * arable_of[fi]) & ~in_croft
        nrot = np.array([len(zr["arable"]) for zr in zone_rows])[fi]
        g = great_field(fsx + gwx[syi, sxi], fsy + gwy[syi, sxi], bid, nrot, seed_reach)
        state = (g + (hash01(bid, 24) * np.maximum(nrot, 1)).astype(np.int64)) % np.maximum(nrot, 1)
        fh = hash01(fid ^ (bid << 48), 25)
        waste = hash01(fid ^ (bid << 48), 26) < rules["furlong_waste_share"]
        croft = in_croft & ~arable
        # its edge frays with the crofts' noise: the blurred river alone draws it
        # as a straight smooth band either side of the water
        meadow = (meadow_n[y0:y1] + rules["meadow_fray"] * (fray2[y0:y1] - 0.5) > 0.35) & ~croft
        open_field = arable & ~meadow          # the waste furlongs lie inside the open field, unhedged
        arable &= ~meadow & ~waste
        tex = np.full(xs.shape, GRASS, dtype=np.int8)
        tt = np.ones(xs.shape + (3,), dtype=np.float32)
        sown = np.zeros(xs.shape, dtype=bool)          # arable: strips and furrows, far-fade
        weight = np.zeros(xs.shape, dtype=np.float32)  # the zone's texture strength
        edge = np.where(croft, cedge, fedge) * VERTEX_M
        for f in range(len(focus_keys)):
            zr = zone_rows[f]
            sel_f = fi == f
            if not sel_f.any():
                continue
            # the arable: the great field's crop, but some furlongs bare
            if zr["arable"]:
                for si, (_, t_, tn, bare) in enumerate(zr["arable"]):
                    sel = sel_f & arable & (state == si)
                    if not sel.any():
                        continue
                    is_bare = fh[sel] < bare
                    tex_s = np.full(is_bare.shape, t_, dtype=np.int8)
                    tint_s = np.broadcast_to(tn, is_bare.shape + (3,)).copy()
                    if zr["bare"] and is_bare.any():
                        tex_s[is_bare] = zr["bare"][0][1]
                        tint_s[is_bare] = zr["bare"][0][2]
                    tex[sel] = tex_s
                    tt[sel] = tint_s
                    sown[sel] = True
                    weight[sel] = 1.0
            for zone, mask in (("croft", croft), ("meadow", meadow), ("pasture", ~croft & ~arable & ~meadow)):
                rows = zr[zone]
                sel = sel_f & mask
                if not rows or not sel.any():
                    continue
                key = (cfid if zone == "croft" else fid) ^ (bid << 48)
                ci = pick_crop(hash01(key[sel], 28), rows)
                tex[sel] = np.array([r_[1] for r_ in rows])[ci]
                tt[sel] = np.array([r_[2] for r_ in rows], dtype=np.float32)[ci]
                weight[sel] = rules["zone_weight_" + zone]
        # the crofts' corn plots are strips too (map3d_fields.csv croft "plot":
        # small strips of corn behind the tofts, or the
        # crofts read as a flat straw sheet at 600 m): sown, their
        # strips along the close
        plot = croft & np.isin(tex, CROP_TEXTURES)
        sown |= plot
        m = ok * within * (weight > 0)
        pasture = ~croft & ~arable & ~meadow
        reach[y0:y1] = within * land[y0:y1]
        drawn = (sown | croft) & (m > 0)
        edge_in[y0:y1] = np.where(drawn, edge, -1.0)
        fkey = np.where(croft, cfid, fid) ^ (bid << 48)
        edge_id[y0:y1] = np.where(drawn, 1 + (hash01(fkey, 71) * 254.999).astype(np.int64), 0).astype(np.uint8)
        # the village's own ground is the crofts' (no hedge rings the houses)
        farmed = ok * within > 0
        hrank[y0:y1] = np.where(croft & land[y0:y1] & (cid >= 0), HEDGE_CROFT,
                                np.where(meadow & (m > 0), HEDGE_MEADOW,
                                         np.where(open_field & farmed, HEDGE_ARABLE, HEDGE_NONE)))
        settled[y0:y1] = reach[y0:y1] * np.where(pasture, rules["pasture_open"], 1.0)
        # a hedge round each croft close; a grass balk between furlongs
        hedge = np.where(croft, 1.0 - rules["croft_hedge_depth"] * np.clip(1.0 - edge / rules["croft_hedge_m"], 0, 1) ** 2, 1.0)
        own = 1.0 + rules["field_shade"] * (2.0 * hash01(np.where(croft, cfid, fid) ^ (bid << 48), 7) - 1.0)
        grain = 1.0 + rules["field_grain"] * (2.0 * grain_n[y0:y1] - 1.0)
        tt *= (hedge * own * grain)[..., None].astype(np.float32)
        grassy = ((croft & ~plot) | meadow | pasture) & (m > 0)
        if grassy.any():
            gh = np.maximum(np.clip(-g_rel[y0:y1] / rules["grass_hollow_m"], 0, 1),
                            np.clip(meadow_n[y0:y1] * rules["grass_wet_gain"], 0, 1))
            gk = np.clip(g_rel[y0:y1] / rules["grass_knoll_m"], 0, 1)
            gw = np.where(pasture | croft, np.clip(1.0 - r_v / np.maximum(reach_v * rules["grass_wear_share"], 1e-6), 0, 1), 0.0)
            fk = hash01(np.where(croft, cfid, fid) ^ (bid << 48), 61)
            gc = g_cloud_a[y0:y1] * (1.0 - fk) + g_cloud_b[y0:y1] * fk
            # patches, not a veil: only past grass_cloud_cut (the mean of a
            # noise darkens every field as a whole)
            gc = np.clip((gc - rules["grass_cloud_cut"]) / (1.0 - rules["grass_cloud_cut"]), 0, 1)
            tt[grassy] = grass_interior(tt[grassy], gh[grassy], gk[grassy], gw[grassy], gc[grassy], rules,
                                        g_broad[y0:y1][grassy])
        soft = np.where(sown, np.clip(edge / rules["field_edge_soft_m"], 0, 1), 1.0)
        farm[y0:y1] = m * soft * weight
        crop[y0:y1] = tex
        # the crop's colour reaches its full tint well before its texture
        # does (field_tint_gain): diluted with the share, a field's rim shows
        # the crop layer's own pale straw as cream patches
        tint[y0:y1] = 1.0 + (tt - 1.0) * np.clip(m * rules["field_tint_gain"], 0, 1)[..., None]
        # the field map: only the arable's colour (far-fade, furrows, strips)
        ftint[y0:y1] = np.where((sown & (m > 0))[..., None], tint[y0:y1], 1.0)
        # each furlong's strips run along or across the line to its village
        ang = np.arctan2(fsy - bcy[bid], fsx - bcx[bid]) + np.where(hash01(fid, 29) < 0.5, 0.0, np.pi / 2) \
            + (hash01(fid, 32) - 0.5) * 0.6
        ang = np.where(plot, hash01(bid, 27) * np.pi, ang)   # field_cells' frame: a close's long axis
        fangle[y0:y1] = np.mod(ang, np.pi) / np.pi
        edge_ang[y0:y1] = np.where(sown & (m > 0), 1 + np.round(fangle[y0:y1] * 254.0), 0).astype(np.uint8)
        # each manor's own shade: a patchwork even where nothing is sown
        jv = (2.0 * hash01(cz, 5) - 1.0) * rules["manor_jitter_value"] * (cid >= 0)
        jh = (2.0 * hash01(cz, 6) - 1.0) * rules["manor_jitter_hue"] * (cid >= 0)
        tint[y0:y1] *= (1.0 + jv)[..., None].astype(np.float32)
        tint[y0:y1, :, 0] *= (1.0 + jh).astype(np.float32)
        tint[y0:y1, :, 2] *= (1.0 - jh).astype(np.float32)
    side_by_side(jobs, sow, range(0, vh, 256))
    del edge_n, snow, warp_x, warp_y, grain_n, gwx, gwy, near_burg, meadow_n, fray2, g_rel, g_cloud_a, g_cloud_b, g_broad

    # the grounds: a field's crop over what grew there, the footprint's
    # trodden earth over both
    tw *= (1.0 - 0.85 * farm)[..., None]
    for t in range(NT):
        tw[..., t] += rules["field_strength"] * farm * (crop == t)
    # the settled ground's woods are thinned (bake_trees settled_clear): within
    # a village's reach the forest floor gives way to grass, or cleared land
    # would read as a dark wood with no trees on it (the woods left standing
    # darken their own floor, woods.png)
    for t in (FOREST, LEAVES):
        moved = tw[..., t] * (rules["settled_grass"] * reach)
        tw[..., t] -= moved
        tw[..., GRASS] += moved
    # the built ground: trodden earth among the yards' grass (all dirt
    # under a light tint reads as a brown pad)
    tw *= (1.0 - rules["footprint_ground_cut"] * foot)[..., None]
    tw[..., DIRT] += rules["footprint_dirt"] * foot
    built = srgb_to_lin(hex_rgb(rules["footprint_tint"])).astype(np.float32)
    block_amt = rules["footprint_block_depth"] * (1.0 - np.minimum(2.0 * foot, 1.0))   # none where real roofs stand
    blocks = (1.0 - block_amt * block_n)[..., None] * built
    tint = tint * (1.0 - foot[..., None]) + blocks * foot[..., None]
    print("bake_world: patchwork %.1f%% of the land sown, %.2f%% built" % (
        100.0 * float(farm[land].mean()), 100.0 * float(foot[land].mean())))
    emap = edge_map(edge_in)
    # a farm on every manor that has no settlement, by its road or its fields
    burg_cells = bake_farmsteads.cells_at(np.where(has_cell, cell_id, -1), k, *np.array([(float(b["x"]) * k, float(b["y"]) * k) for b, *_at in burgs]).T)
    empty = bake_farmsteads.empty_manors(np.flatnonzero(cell_focus != other).tolist(), burg_cells.tolist())
    types = house_types()
    dry = land & has_cell[np.minimum((np.arange(vh) / k).astype(int), ph - 1)][:, np.minimum((np.arange(vw) / k).astype(int), pw - 1)]
    field_m = (emap.astype(np.float32) - EDGE_MAP_ZERO) / EDGE_MAP_PER_M
    farms = bake_farmsteads.lay(empty, rules, types, dry, height, np.where(has_cell, cell_id, -1), k, ground.at(*origin), field_m)
    tread_yards(farms, tw, tint, built, rules, rules["farmstead_worn_m"])
    print("bake_world: %d farmsteads on %d manors without a settlement" % (len({r["burg_code"] for r in farms}), len(empty)))
    farms = [dict(r, x_m=r["x_m"] + origin[0], z_m=r["z_m"] + origin[1]) for r in farms]
    for r in farms:
        taken_ground.add_building(ground, r, types)
    # ...and the windmills on the heights by the fields
    mills = bake_works.lay_windmills([(b, 0.0, 0.0) for b, *_at in burgs], bake_works.by_code(house_rows), bake_works.by_code(farms),
                                     rules, types, bake_works.Country(height, dry, field_m, origin, ground))
    tread_yards([dict(r, x_m=r["x_m"] - origin[0], z_m=r["z_m"] - origin[1]) for r in mills], tw, tint, built, rules, rules["windmill_worn_m"])
    house_rows.extend(farms + mills)
    # ...and last what furnishes them all, each place by its own seed, so that nothing laid before it
    # moves: a market's cross, well and stalls, the goods of the markets and the quays, the smithies,
    # the gardens, the manor houses, the shipyards, and the ricks, carts and woodpiles of the farms
    things = bake_things.lay([(b, origin[0] + float(b["x"]) * M_PER_PX, origin[1] + float(b["y"]) * M_PER_PX) for b, *_at in burgs],
                             bake_works.by_code(house_rows), bake_works.by_code(farms), streets, seats(MAP),
                             hrank == HEDGE_MEADOW, rules, types, bake_works.Country(height, dry, field_m, origin, ground))
    tread_yards([dict(r, x_m=r["x_m"] - origin[0], z_m=r["z_m"] - origin[1]) for r in things if r["type"] in bake_things.YARDS],
                tw, tint, built, rules, rules["thing_yard_worn_m"])
    # and the wall each open settlement would have, beside the rows and not among them
    walls = bake_walls.lay([(b, origin[0] + float(b["x"]) * M_PER_PX, origin[1] + float(b["y"]) * M_PER_PX) for b, *_at in burgs],
                           bake_works.by_code(house_rows), bake_works.by_code(things), streets, rules, types,
                           bake_works.Country(height, dry, field_m, origin, ground), k)
    house_rows.extend(things)
    print("bake_world: %s" % bake_works.tally(house_rows))
    print("bake_world: %s" % bake_things.tally(things))
    return tint, field_map(ftint, fangle), house_rows, walls, streets, quay_rows, settled_map(settled), emap, \
        field_marks(edge_in, edge_id, edge_ang), \
        hedge_map(hrank, rules["hedge_line_smooth_m"] / VERTEX_M, rules["hedge_infield_close_m"] / VERTEX_M,
                  rules["hedge_infield_min_km2"] * 1e6 / VERTEX_M ** 2)


def seats(MAP):
    """The codes of the settlements that are a province's seat (provinces.csv capital_burg)."""
    with open(os.path.join(ROOT, "data", "maps", MAP, "political", "provinces.csv")) as f:
        return {p["capital_burg"] for p in csv.DictReader(f)}


def tread_yards(farms, tw, tint, built, rules, worn_m):
    """The trodden yard of each farmstead or mill of `farms` (rows in metres from the pack's corner),
    painted into the ground's weights `tw` and `tint` in place: earth round the middle of its
    buildings, whole to `worn_m` and gone over the next vertex."""
    middles = {}
    for r in farms:
        middles.setdefault(r["burg_code"], []).append((r["x_m"] / VERTEX_M, r["z_m"] / VERTEX_M))
    worn = worn_m / VERTEX_M
    n = int(math.ceil(worn)) + 1
    for spots in middles.values():
        cx, cy = np.mean(spots, axis=0)
        y0, x0 = max(int(cy) - n, 0), max(int(cx) - n, 0)
        part = np.s_[y0:int(cy) + n + 2, x0:int(cx) + n + 2]
        yy, xx = np.mgrid[part]
        yy, xx = yy[:tw.shape[0] - y0, :tw.shape[1] - x0], xx[:tw.shape[0] - y0, :tw.shape[1] - x0]
        w = np.clip(worn + 0.5 - np.hypot(xx - cx, yy - cy), 0.0, 1.0).astype(np.float32)[..., None]
        tw[part] *= 1.0 - rules["footprint_ground_cut"] * w
        tw[part][..., DIRT] += rules["footprint_dirt"] * w[..., 0]
        tint[part] += (built - tint[part]) * w


EDGE_MAP_ZERO = 128    # bake/field_edges.png: the byte of a field's edge...
EDGE_MAP_PER_M = 2.0   # ...and bytes per metre: inside a field above it, outside below


def edge_map(edge_in):
    """bake/field_edges.png from each vertex's metres to its field's edge
    (-1 outside every field): a SIGNED distance — outside, minus the metres
    to the nearest field — so a bilinear sample runs smooth across a field's
    rim (an unsigned map with a "no field" byte draws the balk along the
    20 m grid). L8: it is read between vertices, which field_marks' bytes
    never are."""
    from scipy import ndimage
    inside = edge_in >= 0.0
    out_m = (ndimage.distance_transform_edt(~inside) - 0.5) * VERTEX_M
    d = np.where(inside, edge_in, -np.maximum(out_m, 0.0))
    return np.clip(np.round(EDGE_MAP_ZERO + d * EDGE_MAP_PER_M), 0, 255).astype(np.uint8)


def field_marks(edge_in, edge_id, edge_ang):
    """bake/field_marks.png, LA8 at the vertices, 0 outside every field. L a
    sown field's strip direction (1 + 254 x its share of a half turn, 0
    unsown): Map3DGroundStrips reads it per vertex, the 40 m field map's
    directions blending into 40 m stairs. A the field's id: where a pixel's
    four vertices belong to two FIELDS the shader parts them by edge_map's
    distances (Map3DGroundBalk.RIM; without it the edge between two furlongs
    steps every 20 m)."""
    inside = edge_in >= 0.0
    return np.stack([np.where(inside, edge_ang, 0), np.where(inside, edge_id, 0)], axis=-1).astype(np.uint8)


HEDGE_NONE, HEDGE_ARABLE, HEDGE_MEADOW, HEDGE_CROFT = 0, 1, 2, 3
HEDGE_RANK_BYTE = 85   # bake/hedge_lines.png A: the rank x this


def infield(hrank, close_v, min_v):
    """The township's IN-FIELD (its open field, meadows and crofts) as one
    hedged whole: closed over `close_v` vertices, its holes filled and
    islands under `min_v` vertices dropped — the ring fence of the township,
    not the outline of every patch of meadow (a hedge round each wet blob
    would snake along the rivers)."""
    from scipy import ndimage
    region = hrank >= HEDGE_ARABLE
    r = int(round(close_v))
    if r > 0:
        yy, xx = np.mgrid[-r:r + 1, -r:r + 1]
        disk = xx * xx + yy * yy <= r * r
        region = ndimage.binary_closing(np.pad(region, r), structure=disk)[r:-r, r:-r] | region
    region = ndimage.binary_fill_holes(region)
    lab, n = ndimage.label(region)
    if n:
        size = ndimage.sum(np.ones_like(lab), lab, np.arange(1, n + 1))
        region &= (size >= min_v)[np.maximum(lab - 1, 0)] & (lab > 0)
    return region


def hedge_map(hrank, smooth_v, close_v=0.0, min_v=0.0):
    """bake/hedge_lines.png, RGBA8 at
    the vertices. The hedges stand where history put them:
    round the township's in-field — its open field, meadows and
    crofts against the common pasture and the woods (`infield`) — and round
    the crofts; inside the open field no hedge parts two furlongs, and the
    meadows, shared and mown like the open field, are open too.

    R the in-field, G the crofts: each region's SIGNED metres to its own edge
    (inside positive), encoded as field_edges.png (EDGE_MAP_ZERO,
    EDGE_MAP_PER_M), taken on the vertex grid and blurred over `smooth_v`
    vertices so the line runs as a soft curve through the 20 m staircase. B is
    unused (far). A hedge is where ANY channel crosses zero: the reader takes
    the least |distance| AFTER each channel's bilinear sample (one channel
    holding the nearest line's distance would cross zero midway between two
    lines, and an unsigned one never reaches zero between two vertices).
    A: the vertex's rank x HEDGE_RANK_BYTE."""
    from scipy import ndimage
    out = np.empty(hrank.shape + (4,), dtype=np.uint8)
    far = min(EDGE_MAP_ZERO + 64.0 * EDGE_MAP_PER_M, 255)
    out[..., 2] = np.uint8(far)
    for c, region in enumerate((infield(hrank, close_v, min_v), hrank >= HEDGE_CROFT)):
        if not region.any() or region.all():
            out[..., c] = np.uint8(far if region.all() else 0)
            continue
        sd = np.where(region, ndimage.distance_transform_edt(region) - 0.5,
                      -(ndimage.distance_transform_edt(~region) - 0.5)).astype(np.float32) * VERTEX_M
        if smooth_v > 0:
            sd = ndimage.gaussian_filter(sd, smooth_v)
        out[..., c] = np.clip(np.round(EDGE_MAP_ZERO + sd * EDGE_MAP_PER_M), 0, 255)
    out[..., 3] = np.minimum(hrank.astype(np.int32) * HEDGE_RANK_BYTE, 255)
    return out


def hedge_distance(hmap):
    """Metres to the nearest hedge line per texel of a hedge_map (the least
    |distance| of its three levels)."""
    d = (hmap[..., :3].astype(np.float32) - EDGE_MAP_ZERO) / EDGE_MAP_PER_M
    return np.abs(d).min(axis=-1)


def settled_map(settled, step=FIELD_MAP_STEP):
    """The settled ground (0..1 per vertex) as bake_trees reads it: L8 at
    one texel per `step` vertices, averaged over the texel."""
    h, w = settled.shape
    hh, ww = h // step, w // step
    a = settled[:hh * step, :ww * step].astype(np.float32).reshape(hh, step, ww, step).mean(axis=(1, 3))
    return np.round(np.clip(a, 0, 1) * 255).astype(np.uint8)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--map", default="")
    ap.add_argument("--jobs", type=int, default=os.cpu_count() or 1,
                    help="processes that lay the settlements out; the result is the same for any number")
    args = ap.parse_args(argv)
    MAP = args.map or default_pack()
    PACK = os.path.join(ROOT, "assets", "maps", MAP)
    CELLS = os.path.join(ROOT, "data", "maps", MAP, "geography", "cells.csv")
    OUT = os.path.join(map3d_dir(MAP), "bake")
    rules = load_rules()
    # a pier's deck height is the runtime's (Map3DLayerHouses seats a pier
    # this far over the sea): harbour keeps the ground under it lower
    rules["map3d_pier_deck_m"] = float(data_index.balance()["map3d_pier_deck_m"])
    SEA_Y = rules["sea_y_m"]
    os.makedirs(OUT, exist_ok=True)
    # raw bake files and previews are read by build_terrain.gd, never imported
    open(os.path.join(OUT, ".gdignore"), "w").close()
    rng = np.random.default_rng(SEED)

    # --- base height at pack resolution ------------------------------------------
    relief = np.asarray(Image.open(os.path.join(PACK, "world_relief.png")).convert("L"), dtype=np.float32)
    ph, pw = relief.shape
    idx = np.asarray(Image.open(os.path.join(PACK, "world_cell_index.png")).convert("RGB")).astype(np.int64)
    has_cell = ~((idx[..., 0] == 255) & (idx[..., 1] == 255) & (idx[..., 2] == 255))
    cell_id = idx[..., 0] | (idx[..., 1] << 8)
    heights = np.zeros(cell_id.max() + 1, dtype=np.float32)
    water = np.zeros(cell_id.max() + 1, dtype=bool)
    for r in csv.DictReader(open(CELLS)):
        i = int(r["cell_id"])
        if i < len(heights):
            heights[i] = float(r["height"])
            water[i] = r["water"] != ""
    # Cells for land and lakes; the relief (detail and all) only for open sea,
    # which lies under an opaque water plane.
    units = np.where(has_cell, heights[cell_id], relief * 100.0 / 255.0) - SEA_LEVEL
    metres = np.where(units >= 0, units * LAND_M_PER_UNIT, units * SEA_M_PER_UNIT)
    metres = landform.ease_low_ground(box(box(metres, BASE_BLUR_PX), BASE_BLUR_PX), rules)

    k = M_PER_PX / VERTEX_M
    vw, vh = round(pw * k), round(ph * k)
    # The padding onto whole regions (an even count each way, the pack
    # centred) fixes the world origin, which the rivers' water lines need.
    cols = -(-vw // REGION)
    cols += cols % 2
    rows = -(-vh // REGION)
    rows += rows % 2
    fw_pad, fh_pad = cols * REGION, rows * REGION
    ox_pad, oy_pad = (fw_pad - vw) // 2, (fh_pad - vh) // 2
    # world position of pack px (0,0), computed here ONCE and reused for the
    # houses below, the rivers' water lines, and world.json's own pack_origin
    # — a drift between those three would silently misplace every house with
    # no test catching it
    origin = ((-fw_pad / 2 + ox_pad) * VERTEX_M, (-fh_pad / 2 + oy_pad) * VERTEX_M)
    height = resize(metres, vw, vh)
    # The shoreline is the pack's own shore loops, not its 50 m pixels: their
    # coverage per vertex ramps the fringe through the water plane, so the
    # coast crosses it where the loop does (no staircase), and the blur can
    # neither sink a coast nor raise a shoal.
    land_loops, lake_loops = read_loops(os.path.join(ROOT, "data", "maps", MAP, "geography", "coasts.csv"))
    cov = coverage(land_loops, lake_loops, vw, vh, k, int(rules["coast_supersample"]))
    land = cov >= 0.5
    # The heights ramp through the plane over coast_ramp_m, not one vertex:
    # a one-vertex ramp stair-steps again wherever the mesh LOD skips it.
    # A symmetric blur keeps the half-coverage line where it was.
    ramp = box(cov, int(round(rules["coast_ramp_m"] / VERTEX_M)))
    height = shore_heights(height, ramp, SEA_Y, rules["shore_m"])

    # The rivers' courses, source -> mouth, smoothed (smooth_open) and in
    # vertex units: the ridges fade out along them, and they are carved below.
    # A course ending inland (a tributary: the pack stops them short of the
    # river they feed) is carried on to the nearest point of another course
    # within river_join_m, found on the others' smoothed curves and appended
    # before its own smoothing, which keeps the last point: the two meet.
    steps = int(rules["river_smooth_steps"])
    with open(os.path.join(ROOT, "data", "maps", MAP, "geography", "rivers.csv")) as f:
        raws = []
        for r in sorted(csv.DictReader(f), key=lambda r: float(r["discharge"] or 0)):
            raw = [(x * k, y * k) for x, y in
                   (tuple(map(float, p.split())) for p in r["points"].split("|") if p.strip())]
            if len(raw) >= 2:
                raws.append((r, raw))
    with open(os.path.join(ROOT, "data", "maps", MAP, "political", "burgs.csv")) as f:
        towns = np.array([(float(b["x"]) * k, float(b["y"]) * k) for b in csv.DictReader(f)])

    def bend(course, n):
        if rules.get("river_meander_m", 0.0) <= 0.0:
            return course
        return meander(course, rules["river_meander_m"] / VERTEX_M, rules["river_meander_wave_m"] / VERTEX_M,
                       n, rules["river_meander_end_m"] / VERTEX_M, towns, rules["river_meander_town_m"] / VERTEX_M)
    # joins are found on the bent courses: a tributary ends ON its river
    smooth = [bend(smooth_open(raw, steps), n) for n, (_, raw) in enumerate(raws)]
    courses, joins, unjoined = [], {}, 0
    for n, (r, raw) in enumerate(raws):
        ex, ey = raw[-1]
        if cov[min(max(int(round(ey)), 0), vh - 1), min(max(int(round(ex)), 0), vw - 1)] >= 0.5:
            at = join_point((ex, ey), [c for m, c in enumerate(smooth) if m != n],
                            rules["river_join_m"] / VERTEX_M)
            if at is None:
                unjoined += 1
            else:
                joins[r["river_code"]] = float(np.hypot(at[0] - ex, at[1] - ey))
                raw = raw + [(float(at[0]), float(at[1]))]
        courses.append((r, bend(smooth_open(raw, steps), n)))

    # --- ridges -------------------------------------------------------------------
    ridge = np.zeros((vh, vw), dtype=np.float32)
    amp, norm = 1.0, 0.0
    for wave_m in relief_waves(rules):
        n = value_noise(rng, vw, vh, wave_m / VERTEX_M)
        ridge += amp * (1.0 - np.abs(2.0 * n - 1.0)) ** 2
        norm += amp
        amp *= rules["relief_ridge_gain"]
    ridge /= norm
    ridge -= ridge[land].mean()
    ridge *= river_fade([c for _, c in courses], vw, vh, rules["river_ridge_fade_m"] / VERTEX_M,
                        rules["river_head_m"] / VERTEX_M, rules["river_head_share"])
    coast_steps = int(rules["relief_ridge_coast_m"] / VERTEX_M)
    from_coast = distance_steps(~land, coast_steps) / coast_steps
    srng = np.random.default_rng(int(rules["relief_swell_seed"]))   # its own stream
    lift = np.clip((height - rules["relief_ridge_from_m"])
                   / (rules["relief_ridge_full_m"] - rules["relief_ridge_from_m"]), 0, 1)
    # the fringe (0 < ramp < 1) keeps its ramp through the water plane
    height = np.where(ramp >= 1.0, np.maximum(height + rules["relief_ridge_m"] * lift * from_coast * ridge * 2.0,
                                             SEA_Y + rules["shore_m"]), height)
    # the low ground rolls: slow swells, gone at the shore and by the rivers
    swell = sum(rules["relief_swell_m"] / n * (2.0 * value_noise(srng, vw, vh, rules["relief_swell_wave_m"] / n / VERTEX_M) - 1.0)
                for n in (1, 2, 4))
    height = np.where(ramp >= 1.0, np.maximum(height + swell * from_coast * np.clip((height - SEA_Y) / 60.0, 0, 1),
                                             np.minimum(height, SEA_Y + rules["shore_m"])), height)
    del ridge, lift, swell
    height = terrace(height, ramp, land, from_coast, rules, vw, vh, [c for _, c in courses])

    # --- rivers -------------------------------------------------------------------
    # Carved after the ridges and the shore (so a bed is measured from the
    # final ground) and before the slope (so the banks read as slope). Each
    # course, source -> mouth, is resampled every vertex, trimmed to the land
    # (river_span), and its bed falls every step to the sea. The LARGEST
    # rivers carve first: a tributary then reads the valley its river has
    # already cut and its bed falls into the confluence (carved first, it would
    # measure the uncut ground and end up to 110 m over its river).
    wet = np.zeros((vh, vw), dtype=np.float32)
    # their own stream: nothing sown after them moves
    lrng = np.random.default_rng(int(rules["erosion_seed"]))
    wobble = 1.0 + rules["valley_wobble"] * (2.0 * value_noise(lrng, vw, vh, rules["valley_wobble_wave_m"] / VERTEX_M) - 1.0)
    bumps = sum(rules["erosion_rough_m"] / n * (2.0 * value_noise(lrng, vw, vh, rules["erosion_rough_wave_m"] / n / VERTEX_M) - 1.0)
                for n in (1, 2, 4))
    rivers_out, laid = [], []
    gamma = taper_gamma()   # screens/map3d/balance.csv map_river_taper_gamma
    floor = SEA_Y - rules["shore_m"] - rules["river_depth_m"]
    ox_m, oz_m = origin
    for r, course in reversed(courses):
        pts = resample_line(course, 1.0)   # vertex units, 20 m apart
        gi = np.clip(np.round(pts).astype(np.int64), 0, [vw - 1, vh - 1])
        span = river_span(cov[gi[:, 1], gi[:, 0]])
        if span is None or span[1] - span[0] < 2:
            continue
        pts, gi = pts[span[0]:span[1]], gi[span[0]:span[1]]
        c = cov[gi[:, 1], gi[:, 0]]
        ground = height[gi[:, 1], gi[:, 0]]
        # inland = past the shore's ramp (ramp 1), where land holds its height
        bed = river_bed(ground, rules["river_depth_m"], rules["river_min_drop_m"], floor,
                        restart=ramp[gi[:, 1], gi[:, 0]] >= 1.0)
        if c[-1] < 0.5 and rules.get("river_mouth_grade", 0.0) > 0.0:
            # a true mouth comes down to the sea on a gentle grade, cutting
            # its own valley through a cliff coast — it never falls off one
            # (a white curtain into the sea)
            to_end = (len(bed) - 1 - np.arange(len(bed))) * VERTEX_M
            bed = np.minimum(bed, SEA_Y - rules["river_depth_m"] + rules["river_mouth_grade"] * to_end)
        w_mouth = float(np.clip(rules["river_k"] * np.sqrt(max(float(r["discharge"] or 0), 0.0)),
                                rules["river_min_w_m"], rules["river_max_w_m"]))
        widths = river_widths(len(pts), w_mouth, gamma, rules["river_source_w_m"])
        n_mouth = max(int(rules["river_mouth_m"] / VERTEX_M), 1)
        mouth = river_mouth(len(pts), n_mouth, bool(c[-1] < 0.5))
        widths = widths * (1.0 + rules.get("river_mouth_widen", 1.0) * mouth)
        # a port at the mouth keeps the river its quays are laid along
        e_hold = town_hold(pts, towns, rules.get("river_estuary_town_m", 0.0) / VERTEX_M)
        widths = widths * (1.0 + (estuary(len(pts), int(rules.get("river_estuary_m", 0.0) / VERTEX_M),
                                          bool(c[-1] < 0.5), rules.get("river_estuary_widen", 0.0),
                                          rules.get("river_estuary_power", 2.0),
                                          rules.get("river_estuary_wobble", 0.0),
                                          rules.get("river_estuary_wobble_m", 400.0) / VERTEX_M,
                                          len(rivers_out)) - 1.0) * e_hold)
        # open sea (cov 0) is never dug: the water line still reaches it
        cut = c > 0.0
        landform.valley(height, wet, pts[cut], bed[cut], widths[cut] / VERTEX_M, rules, wobble)
        laid.append((r, pts, bed, widths, mouth, cut))
    # no valley leaves another river, or its own upper reach, hanging over it
    valleys = [(pts[cut], bed[cut], widths[cut] / VERTEX_M) for _r, pts, bed, widths, _m, cut in laid]
    for _ in range(3):
        landform.graded(valleys, rules, height)
        for valley in valleys:
            landform.valley(height, wet, *valley, rules, wobble)
    for (r, pts, bed, widths, mouth, cut), valley in zip(laid, valleys):
        bed[cut] = valley[1]
        # the water never stands under the sea it runs to (river_over_sea_m
        # over it, as over the fringe and at the mouth), so the line keeps falling
        water = np.maximum(bed + rules["river_depth_m"] * rules["river_fill"],
                           SEA_Y + rules["river_over_sea_m"])
        if r["river_code"] in joins:   # the joined stretch: the last few samples
            water = join_water(water, len(pts) - int(np.ceil(joins[r["river_code"]])) - 1)
        keep = list(range(0, len(pts), 3)) + ([len(pts) - 1] if (len(pts) - 1) % 3 else [])
        rivers_out.append({"code": r["river_code"], "points": [
            [round(ox_m + pts[i, 0] * VERTEX_M, 1), round(oz_m + pts[i, 1] * VERTEX_M, 1),
             round(float(water[i]), 2), round(float(widths[i]), 1), round(float(mouth[i]), 3)]
            for i in keep]})
    wet *= land
    # the hills carved by running water, down to the rivers in their valleys
    height = landform.erode(height, land, wet, rules, bumps)
    del wobble, bumps

    # --- texture weights ------------------------------------------------------------
    wts = np.zeros((ph, pw, 16), dtype=np.float32)
    for n in range(4):
        img = Image.open(os.path.join(PACK, f"world_biome_weights_{n}.png")).convert("RGBA").resize((pw, ph), Image.BILINEAR)
        wts[..., n * 4:n * 4 + 4] = np.asarray(img, dtype=np.float32)
    total = wts.sum(axis=2)
    safe = np.where(total > 0, total, 1.0)
    tw = np.zeros((vh, vw, NT), dtype=np.float32)
    biome_tw = np.zeros((ph, pw, NT), dtype=np.float32)
    for biome, mix in BIOME_MIX.items():
        share = wts[..., biome - 1] / safe
        for t, f in mix.items():
            biome_tw[..., t] += share * f
    biome_tw[total <= 0, GRASS] = 1.0
    # Interlocking edges: each vertex samples the (blurred) weights at a
    # point pushed off by a smooth noise field, so a boundary between two
    # grounds meanders and tongues into its neighbour instead of blurring.
    wave_v = rules["edge_warp_wave_m"] / VERTEX_M
    amp_v = rules["edge_warp_m"] / VERTEX_M
    dx = (value_noise(rng, vw, vh, wave_v) - 0.5) * 2.0 * amp_v
    dy = (value_noise(rng, vw, vh, wave_v) - 0.5) * 2.0 * amp_v

    def lay_texture(t):
        smooth = resize(box(biome_tw[..., t], WEIGHT_BLUR_PX), vw, vh)
        for y0 in range(0, vh, 512):
            y1 = min(y0 + 512, vh)
            ys, xs = np.mgrid[y0:y1, 0:vw].astype(np.float32)
            tw[y0:y1, :, t] = np.maximum(sample_bilinear(smooth, xs + dx[y0:y1], ys + dy[y0:y1]), 0)
    side_by_side(args.jobs, lay_texture, range(NT))
    del wts, biome_tw

    gy, gx = np.gradient(height, VERTEX_M)
    slope = np.hypot(gx, gy)
    ls = np.sort(slope[land][::7])
    pct = lambda p: float(ls[min(int(p * len(ls)), len(ls) - 1)])
    t_rock = np.clip((slope - pct(SLOPE_ROCKY[0])) / max(pct(SLOPE_ROCKY[1]) - pct(SLOPE_ROCKY[0]), 1e-6), 0, 1)
    t_cliff = np.clip((slope - pct(SLOPE_CLIFF[0])) / max(pct(SLOPE_CLIFF[1]) - pct(SLOPE_CLIFF[0]), 1e-6), 0, 1)
    del gx, gy, slope
    # A carved river's banks are steep by construction, not rock: without
    # this the cliff texture draws a pixelated blue-grey scar where a river
    # meets the sea.
    # (widened to river_bank_rock_reach_m: the carve's walls stand beyond
    # the wet band itself)
    bank = np.clip(rules["river_bank_rock_hold"]
                   * box(wet, int(rules["river_bank_rock_reach_m"] / VERTEX_M)), 0, 1)
    # ...nor is a low coast where a carved mouth meets the shore ramp (the
    # band there is already 0: `wet` only counts on land)
    bank = np.maximum(bank, np.clip((rules["low_rock_free_m"] - (height - SEA_Y)) / 30.0, 0, 1))
    t_cliff *= 1.0 - bank
    t_rock *= 1.0 - bank
    del bank
    # scree and bare soil belong to the uplands: on a
    # lowland slope -- a valley side, a coastal bank -- they draw pale grey
    # blotches that read as mould on the grass
    up = np.clip((height - SEA_Y - rules["rock_from_m"]) / max(rules["rock_full_m"] - rules["rock_from_m"], 1.0), 0, 1)
    t_rock *= rules["rock_low_share"] + (1.0 - rules["rock_low_share"]) * up
    # the scree broken by tongues of grass (an even
    # grey band below every scarp reads as a pasted strip); its own stream
    if rules.get("rock_break", 0.0) > 0.0:
        rb = value_noise(np.random.default_rng(SEED + 51), vw, vh, rules["rock_break_wave_m"] / VERTEX_M) * 0.6 \
            + value_noise(np.random.default_rng(SEED + 52), vw, vh, rules["rock_break_wave_m"] * 0.35 / VERTEX_M) * 0.4
        # read through a warp: thresholded, a value noise traces its square
        # grid as straight edges (rectangles of rubble)
        brng = np.random.default_rng(SEED + 53)
        wv, wa = rules["rock_break_wave_m"] * 0.6 / VERTEX_M, rules["rock_break_wave_m"] * 0.3 / VERTEX_M
        bdx = (value_noise(brng, vw, vh, wv) * 2.0 - 1.0) * wa
        bdy = (value_noise(brng, vw, vh, wv) * 2.0 - 1.0) * wa
        for y0 in range(0, vh, 512):
            y1 = min(y0 + 512, vh)
            ys, xs = np.mgrid[y0:y1, 0:vw].astype(np.float32)
            t_rock[y0:y1] *= 1.0 - rules["rock_break"] * np.clip(
                (0.55 - sample_bilinear(rb, xs + bdx[y0:y1], ys + bdy[y0:y1])) / 0.3, 0, 1)
        del rb, bdx, bdy
    del up
    hn = np.clip(height / max(float(height.max()), 1.0), 0, 1)
    keep = 1.0 - 0.85 * t_rock
    for t in (GRASS, LEAVES, DIRT, SAND, FOREST):
        tw[..., t] *= keep
    tw[..., ROCKY] += 1.2 * t_rock * (1 - t_cliff)
    tw[..., SOIL] += 0.9 * t_rock * (1 - hn) * (1 - t_cliff)
    tw[..., CLIFF] += 2.5 * t_cliff * np.maximum(hn, 0.35)
    # The snow line: above snow_line_lo of the highest
    # ground snow comes in, full by snow_line_hi — on the 3D map's own ridges
    # as well as the pack's snowy biomes — thinner on the steepest faces,
    # where rock shows through.
    # The line itself (even, the snow caps read as pale plaster
    # with a ruled rim): broken by its own noise — its own stream, so nothing
    # sown after it moves — into tongues and patches, and thinned on the steep
    # rock, where snow does not lie, so ribs of crag show through the cap.
    snow_rng = np.random.default_rng(SEED + 13)
    snow_n = (value_noise(snow_rng, vw, vh, rules["snow_edge_wave_m"] / VERTEX_M) * 0.65
              + value_noise(snow_rng, vw, vh, rules["snow_edge_wave_m"] * 0.3 / VERTEX_M) * 0.35)
    hn_snow = hn + (snow_n - 0.5) * 2.0 * rules["snow_edge_noise"]
    # snow lies longer on the slopes turned from the sun: the north faces take
    # the line lower, so a cap runs down its shaded side instead of ruling an arc
    # (the pack's rows run south, so ground rising toward the south faces north)
    # (one-sided: a south face keeps the height's own line — lowering it bares
    # a scree tongue across the glacier)
    north = np.maximum(np.tanh(np.gradient(height, VERTEX_M, axis=0) / 0.3), 0.0)
    hn_snow += rules["snow_north_gain"] * north
    del north
    snow = np.clip((hn_snow - rules["snow_line_lo"]) / max(rules["snow_line_hi"] - rules["snow_line_lo"], 1e-6), 0, 1)
    # under the snow a band of scree and bare rock, not grass up to its rim —
    # a mountain's snow ends above a grey margin, not on a lawn
    band = np.clip((hn_snow - (rules["snow_line_lo"] - rules["snow_scree_band"]))
                   / max(rules["snow_scree_band"], 1e-6), 0, 1) * (1.0 - snow)
    tw[..., SCREE] += rules["snow_scree_weight"] * band
    # the high plateaus break into ridges and gullies below the snow:
    # a band of height share ridge_lo..ridge_hi, frayed by the snow edge noise
    ridge = np.clip((hn_snow - rules["ridge_lo"]) / max(rules["ridge_hi"] - rules["ridge_lo"], 1e-6), 0, 1) \
        * (1.0 - snow) * (1.0 - t_cliff)
    tw[..., RIDGE] += rules["ridge_weight"] * ridge
    del ridge
    del snow_n, hn_snow, band
    tw[..., SNOW] += rules["snow_weight"] * snow * (1.0 - rules["snow_steep_cut"] * t_cliff) \
        * (1.0 - rules["snow_scree_cut"] * t_rock)
    del snow
    # The beach fades out by the share of land around a vertex (a box of
    # BEACH_M: a 4-neighbour step count cuts it on a diamond staircase) and
    # under BEACH_MAX_M; the whole mask is then sampled along the grounds'
    # warp, so both its edges fray like theirs (the height fade alone draws a
    # straight line across a steep coast).
    inland = box(land.astype(np.float32), int(BEACH_M / VERTEX_M))
    flat = (np.clip((1.0 - inland) / rules["beach_fade_share"], 0, 1)
            * np.clip((BEACH_MAX_M - height) / rules["beach_fade_height_m"], 0, 1))
    del inland
    beach = np.empty_like(flat)
    for y0 in range(0, vh, 512):
        y1 = min(y0 + 512, vh)
        ys, xs = np.mgrid[y0:y1, 0:vw].astype(np.float32)
        beach[y0:y1] = sample_bilinear(flat, xs + dx[y0:y1], ys + dy[y0:y1])
    # The warp may carry it up to edge_warp_m: never onto a cliff, nor above
    # twice BEACH_MAX_M (that cap falls on the steep ground, where it hides).
    beach *= land * (1.0 - t_cliff) * np.clip((2.0 * BEACH_MAX_M - height) / rules["beach_fade_height_m"], 0, 1)
    # beaches come and go along the shore (an even
    # sand rim outlines every coast): a slow noise of its own stream widens
    # some reaches and leaves others grass to the water
    if rules.get("beach_break", 0.0) > 0.0:
        bn = value_noise(np.random.default_rng(SEED + 23), vw, vh, rules["beach_break_wave_m"] / VERTEX_M)
        beach *= np.clip((bn - rules["beach_break"]) / 0.25, 0, 1.3)
        beach = np.clip(beach, 0, 1)
    del dx, dy, flat
    # The shore is dirt_floor (lighter, warmer and grainier than sand_03,
    # whose own tone the colour map cannot lighten) with sand as its second
    # texture at a share that varies on a short wave but stays under a half:
    # were the two to trade first place, the vertex's base would flip and
    # Terrain3D would draw 20 m blocks.
    grain = rules["beach_sand_share"] * value_noise(rng, vw, vh, rules["beach_grain_wave_m"] / VERTEX_M)
    tw[..., DIRT] += 2.0 * beach * (1.0 - grain)
    tw[..., SAND] += 2.0 * beach * grain
    del grain
    tint, fmap, house_rows, town_walls, streets, quays, smap, emap, marks, hmap = sow_patchwork(tw, rules, MAP, OUT, PACK, has_cell, cell_id, land, height, hn,
                               t_rock, beach, wet, k, vw, vh, pw, ph, origin, rivers_out, args.jobs)
    # read by Map3DView for the patched terrain shader (Map3DGroundTint):
    # FIELD_MAP_STEP vertices to a texel, from the pack's own corner
    Image.fromarray(fmap, "RGBA").save(os.path.join(OUT, "fields.png"))
    Image.fromarray(smap, "L").save(os.path.join(OUT, "settled.png"))
    Image.fromarray(emap, "L").save(os.path.join(OUT, "field_edges.png"))
    Image.fromarray(marks, "LA").save(os.path.join(OUT, "field_marks.png"))
    Image.fromarray(hmap, "RGBA").save(os.path.join(OUT, "hedge_lines.png"))
    print("bake_world: %.2f%% of the vertices within 10 m of a hedge line" % (
        100.0 * float((hedge_distance(hmap) < 10.0).mean())))
    del fmap, smap, emap, marks, hmap
    del t_rock, t_cliff, keep, beach
    depth = np.clip(-height / 150.0, 0, 1)
    tw[~land] = 0.0
    tw[..., SAND] += np.where(land, 0.0, 1.0 - depth)
    tw[..., SOIL] += np.where(land, 0.0, depth)
    del depth, hn

    # the wet soil beside the water is dirt_floor (land only)
    tw[..., DIRT] += rules["river_wet_weight"] * wet
    tw = sharpen_weights(tw, rules)
    split_variants(tw, height, rules)

    # --- control: top two per vertex --------------------------------------------------
    control = np.zeros((vh, vw), dtype=np.uint32)
    bands = range(0, vh, 256)
    dithers = [rng.uniform(-rules["blend_dither"], rules["blend_dither"], tw[y0:y0 + 256].shape[:2]) for y0 in bands]

    def top_two(y0):
        s = lead_variants(tw[y0:y0 + 256])
        order = np.argsort(-s, axis=2)
        b1, b2 = order[..., 0], order[..., 1]
        w1 = np.take_along_axis(s, b1[..., None], 2)[..., 0]
        w2 = np.take_along_axis(s, b2[..., None], 2)[..., 0]
        blend = blend_byte(w1, w2, dithers[y0 // 256])
        # a faint overlay is cut (perf): each one makes
        # Terrain3D sample a second texture at four vertices for a trace no
        # one sees — a fifth of the land blended, half of it under 8%
        blend = np.where(blend < int(round(255 * rules["blend_floor"])), 0, blend).astype(np.uint32)
        control[y0:y0 + 256] = (b1.astype(np.uint32) << 27) | (b2.astype(np.uint32) << 22) | (blend << 14)
    side_by_side(args.jobs, top_two, bands)
    del dithers

    # --- colour map ----------------------------------------------------------------------
    mult_lin = np.zeros((NT, 3))
    for t, key in enumerate(TEXTURE_KEYS):
        a = np.asarray(Image.open(os.path.join(TEX, f"{key}_alb_ht.png")).convert("RGB").resize((64, 64)), dtype=np.float64) / 255.0
        mean_lin = srgb_to_lin(a).reshape(-1, 3).mean(0)
        if t in CROP_TEXTURES:
            mult_lin[t] = 1.0   # the crops wear their own tint (sow_patchwork)
            continue
        far = rules["far_color_sand"] if t == SAND else rules["far_color_snow"] if t == SNOW \
            else rules["far_color_cliff"] if t == CLIFF else FAR_COLOR[t]
        mult_lin[t] = np.clip(srgb_to_lin(hex_rgb(far)) / np.maximum(mean_lin, 1e-4), 0, 1)
    color_lin = np.zeros((vh, vw, 3), dtype=np.float32)
    wsum = np.maximum(tw.sum(axis=2), 1e-6)
    for t in range(NT):
        color_lin += (tw[..., t] / wsum)[..., None] * mult_lin[t].astype(np.float32)
    # Snow wears none of the country's drift: the macro hue, the
    # manors' own shades and the fields would turn the snow line mint-green.
    snow_share = (tw[..., SNOW] / wsum).astype(np.float32)
    del tw, wsum
    macro = value_noise(rng, vw, vh, MACRO_WAVE_M / VERTEX_M)
    hue = value_noise(rng, vw, vh, MACRO_WAVE_M * 0.7 / VERTEX_M)
    color_lin *= (1.0 - rules["macro_depth"] * macro)[..., None]
    color_lin[..., 0] *= 1.0 - rules["macro_hue_depth"] * hue
    color_lin[..., 2] *= 1.0 - rules["macro_hue_depth"] * (1.0 - hue)
    color_lin *= (1.0 - rules["river_wet_darken"] * wet)[..., None]
    # moisture (else one yellow-olive note from
    # coast to hill): the country by its rivers and its coast greener and
    # cooler, the dry high ground golden — a warm/cool split under the macro
    # drift. Reads no random stream, so nothing after it moves.
    river_near = np.clip(box(wet, int(rules["moist_river_m"] / VERTEX_M)) * rules["moist_river_gain"], 0, 1)
    coast_near = 1.0 - box(land.astype(np.float32), int(rules["moist_coast_m"] / VERTEX_M))
    moist = np.clip(river_near + coast_near * rules["moist_coast_gain"], 0, 1)
    dry = (1.0 - moist) * np.clip((height - SEA_Y - rules["dry_from_m"]) / max(rules["dry_full_m"] - rules["dry_from_m"], 1.0), 0, 1)
    color_lin[..., 0] *= 1.0 - rules["moist_green"] * moist
    color_lin[..., 2] *= 1.0 - 0.4 * rules["moist_green"] * moist
    color_lin[..., 1] *= 1.0 - 0.35 * rules["dry_gold"] * dry
    color_lin[..., 2] *= 1.0 - rules["dry_gold"] * dry
    del river_near, coast_near, moist, dry
    # the patchwork's fields, hedges, villages and each manor's own shade
    color_lin *= tint
    del tint
    color_lin += (mult_lin[SNOW].astype(np.float32) - color_lin) * snow_share[..., None]
    del snow_share
    del wet
    rgba = np.empty((vh, vw, 4), dtype=np.uint8)
    for y0 in range(0, vh, 512):
        rgba[y0:y0 + 512, :, :3] = np.round(lin_to_srgb(color_lin[y0:y0 + 512]) * 255).astype(np.uint8)
    rgba[..., 3] = 128  # neutral roughness
    del color_lin

    # --- pad onto whole regions, the pack centred (sizes above) ------------------------------
    fw, fh, ox, oy = fw_pad, fh_pad, ox_pad, oy_pad
    hp = np.full((fh, fw), -SEA_LEVEL * SEA_M_PER_UNIT, dtype=np.float32)
    hp[oy:oy + vh, ox:ox + vw] = height
    cp = np.full((fh, fw), (SOIL << 27) | (SOIL << 22), dtype=np.uint32)
    cp[oy:oy + vh, ox:ox + vw] = control
    colp = np.full((fh, fw, 4), 255, dtype=np.uint8)
    colp[..., 3] = 128
    colp[oy:oy + vh, ox:ox + vw] = rgba
    hp.tofile(os.path.join(OUT, "height.r32"))
    # the WAR ROOM reads the heights directly (WarBake): the pack's own vertices
    # as half floats (~1 m at these heights, its contours are 100 m) — the
    # padded float32 grid is more than twice the size and stays out of git
    height.astype(np.float16).tofile(os.path.join(OUT, "height_war.r16"))
    cp.view(np.float32).tofile(os.path.join(OUT, "control.r32"))
    colp.tofile(os.path.join(OUT, "color.rgba8"))
    Image.fromarray(rgba[::6, ::6, :3]).save(os.path.join(OUT, "color_preview.png"))
    Image.fromarray(np.clip((height[::6, ::6] + 300) / 3000 * 255, 0, 255).astype(np.uint8)).save(
        os.path.join(OUT, "height_preview.png"))

    world = {
        "m_per_px": M_PER_PX, "vertex_m": VERTEX_M, "region_size": REGION,
        "pack_px": [pw, ph], "vertices": [vw, vh], "padded": [fw, fh],
        # world position of the padded image's corner, and of pack px (0,0)
        "import_corner": [-fw * VERTEX_M / 2, -fh * VERTEX_M / 2],
        "pack_origin": list(origin),
        "sea_y": SEA_Y,
        "height_range": [float(height.min()), float(height.max())],
        "slope_percentiles": [pct(SLOPE_ROCKY[0]), pct(SLOPE_ROCKY[1]), pct(SLOPE_CLIFF[1])],
        "far_multipliers_lin": mult_lin.round(3).tolist(),
    }
    json.dump(world, open(os.path.join(OUT, "world.json"), "w"), indent=1)
    # each river's water line, source -> mouth, in world metres (the frame of
    # pack_origin): [x, z, water_y, width_m, mouth 0..1]; build_terrain.gd
    # copies it beside the scene for the water mesh
    with open(os.path.join(OUT, "rivers.json"), "w") as f:
        json.dump({"rivers": rivers_out}, f)
    with open(os.path.join(OUT, "houses.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, ["burg_code", "rank", "x_m", "z_m", "yaw_deg", "type", "scale", "height_scale",
                              "stretch", "wall", "roof", "y_m"])
        w.writeheader()
        for r in sorted(house_rows, key=lambda r: (r["burg_code"], r["rank"])):
            w.writerow(r)
    with open(os.path.join(OUT, "town_walls.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, bake_walls.COLUMNS, lineterminator="\n")
        w.writeheader()
        w.writerows(sorted(town_walls, key=lambda r: (r["burg_code"], r["rank"])))
    print("bake_world: %d pieces of wall planned round %d open settlements" % (len(town_walls), len({r["burg_code"] for r in town_walls})))
    with open(os.path.join(OUT, "streets.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, ["burg_code", "rank", "half_m", "points"])
        w.writeheader()
        w.writerows(sorted(streets, key=lambda r: (r["burg_code"], r["rank"])))
    with open(os.path.join(OUT, "quays.csv"), "w", newline="") as f:
        w = csv.DictWriter(f, ["burg_code", "top_m", "points", "gaps"], lineterminator="\n")
        w.writeheader()
        w.writerows(quays)
    print("bake_world: %d houses over %d settlements" % (
        len(house_rows), len({r["burg_code"] for r in house_rows})))
    summary = {k: v for k, v in world.items() if k != "far_multipliers_lin"}
    summary["rivers"] = len(rivers_out)
    summary["rivers_joined"] = len(joins)
    summary["rivers_left_short"] = unjoined
    print(json.dumps(summary))
    bake_inputs.stamp("world", MAP)


if __name__ == "__main__":
    main()
