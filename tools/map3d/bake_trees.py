#!/usr/bin/env python3
"""Plant the 3D map's woods.

Reads a finished bake (bake_world.py's height.r32, world.json, fields.png,
houses.csv, rivers.json) plus the pack's biome weights and roads, and writes
bake/trees.bin: one tree CLUMP per row, float32 x_m, y_m, z_m, yaw_rad,
scale, kind — world metres in the frame of world.json; kind is the clump's
SPECIES, a row of data/screens/map3d/map3d_tree_species.csv.

A clump stands on a blue-noise (Poisson-disk) set no two of whose points are
nearer than data/screens/map3d/map3d_trees.csv `poisson_r_m` (about a clump's footprint,
so the woods are never too dense), kept with the chance
its ground is wooded: each biome's own share (`biome_<id>` rows), swung by a
slow grove noise so woods gather and open into clearings (clustered,
not scattered), capped inside a wood (`wood_cap`) and opened by glades, with
a few lone clumps on open land. Each clump's species is picked from the
ground under it (`pick_species`: biome shares, height, a slow noise per
species so a mixed wood holds patches of each). Never in water, on a sown field, a road, a river's bank, a
settlement, a cliff or above the snow line; the roads, rivers and buildings are
asked of the taken ground (taken_ground.py), at the clump's own spot.

A re-run plants the same wood. The candidates' spacing comes from one seeded
stream that reads nothing of the ground; everything else a clump draws (`own`)
comes from its own place, so a clump lost here changes no clump elsewhere.

  python3 tools/map3d/bake_trees.py [--map ID]
"""
import argparse
import csv
import json
import os
import sys

import numba
import numpy as np
from PIL import Image

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from packs import default_pack, map3d_dir  # noqa: E402
import data_index  # noqa: E402
import taken_ground  # noqa: E402
from bake_world import hash01, house_types  # noqa: E402
from bake_things import GARDEN  # noqa: E402
from taken_ground import BUILDING, RIVER, ROAD  # noqa: E402
import bake_inputs  # noqa: E402
SEED = 20260930
HABITS = {"wood": 0, "lone": 1, "hedge": 2, "bank": 3, "hedgerow": 4, "garden": 5}
EDGE_ZERO, EDGE_PER_M = 128.0, 2.0   # bake_world EDGE_MAP_ZERO / _PER_M (field_edges.png, hedge_lines.png)
WOOD_MAP_STEP = 2   # vertices per woods.png texel (40 m), bake_world's FIELD_MAP_STEP


def load_rules():
    """data/screens/map3d/map3d_trees.csv: (rules {key: number}, {biome id: woodedness})."""
    rules, biome = {}, {}
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_trees.csv")) as f:
        for r in csv.DictReader(f):
            k = r["key"]
            if k.startswith("biome_"):
                biome[int(k[6:])] = float(r["value"])
            else:
                rules[k] = float(r["value"])
    return rules, biome


def load_species(path=None):
    """data/screens/map3d/map3d_tree_species.csv as a list of dicts: kind, habit (HABITS),
    conifer, cells, crowns, spread_m, size, biome weights (16), h_gain, weight,
    enabled — every row, enabled or waiting for its art."""
    out = []
    with open(path or os.path.join(ROOT, "data", "screens", "map3d", "map3d_tree_species.csv")) as f:
        for r in csv.DictReader(f):
            w = np.zeros(16, np.float32)
            for part in r["biomes"].split("|"):
                if part.strip():
                    b, v = part.split(":")
                    w[int(b) - 1] = float(v)
            cells = [int(c) for c in r["cells"].split("|") if c.strip()]
            out.append({"kind": int(r["kind"]), "name": r["name"], "habit": HABITS[r["habit"]],
                        "conifer": r["form"] == "conifer", "cells": cells,
                        "crowns": int(r["crowns"]), "spread_m": float(r["spread_m"]),
                        "size": float(r["size"]), "biomes": w, "h_gain": float(r["h_gain"]),
                        "weight": float(r["weight"]),
                        "enabled": int(r["enabled"]) == 1 and len(cells) > 0})
    return out


def lattice01(seed, ix, iz):
    """A fixed pseudo-random number in [0, 1) for each cell (ix, iz)."""
    a = (np.asarray(iz, np.int64) << 32) ^ (np.asarray(ix, np.int64) & 0xFFFFFFFF)
    return hash01(a.astype(np.uint64), seed)


def own(seed, x, z):
    """A fixed pseudo-random number in [0, 1) for each place (x, z), to half a
    metre: what stands there draws it, whatever stands elsewhere."""
    return lattice01(seed, np.round(np.asarray(x, np.float64) * 2.0), np.round(np.asarray(z, np.float64) * 2.0))


def noise_at(seed, x, z, wave):
    """Smooth value noise in 0..1 at points (x, z) in metres, one lattice cell
    per `wave` metres — value_noise's sampled at the points alone."""
    fx, fz = np.asarray(x, np.float64) / wave, np.asarray(z, np.float64) / wave
    x0, z0 = np.floor(fx).astype(np.int64), np.floor(fz).astype(np.int64)
    tx, tz = fx - x0, fz - z0
    tx, tz = tx * tx * (3 - 2 * tx), tz * tz * (3 - 2 * tz)
    a, b = lattice01(seed, x0, z0), lattice01(seed, x0 + 1, z0)
    c, d = lattice01(seed, x0, z0 + 1), lattice01(seed, x0 + 1, z0 + 1)
    top = a + (b - a) * tx
    return top + (c + (d - c) * tx - top) * tz


def poisson_disk(width_m, height_m, r, rng, trials):
    """A blue-noise set over [0, width_m) x [0, height_m): no two points
    nearer than r. Dart throwing on a grid of r/sqrt(2) cells (one point a
    cell at most) in nine phases, the cells of one phase three apart so their
    darts cannot meet; each phase throws one dart per empty cell, `trials`
    rounds. Seeded by `rng`: the same call is the same set.
    Returns (N, 2) metres."""
    cell = r / np.sqrt(2.0)
    gw, gh = int(np.ceil(width_m / cell)), int(np.ceil(height_m / cell))
    pad = 3
    px = np.full((gh + 2 * pad, gw + 2 * pad), np.nan, np.float32)
    pz = np.full_like(px, np.nan)
    r2 = np.float32(r * r)
    for _t in range(int(trials)):
        for oy in range(3):
            for ox in range(3):
                ys = np.arange(oy, gh, 3)
                xs = np.arange(ox, gw, 3)
                if len(ys) == 0 or len(xs) == 0:
                    continue
                sy = slice(oy + pad, oy + pad + 3 * len(ys), 3)
                sx = slice(ox + pad, ox + pad + 3 * len(xs), 3)
                cx = ((xs[None, :] + rng.random((len(ys), len(xs)))) * cell).astype(np.float32)
                cz = ((ys[:, None] + rng.random((len(ys), len(xs)))) * cell).astype(np.float32)
                _throw(px, pz, sy.start, sx.start, cx, cz, (cx < width_m) & (cz < height_m), r2)
    got = ~np.isnan(px)
    return np.stack([px[got], pz[got]], axis=1).astype(np.float64)


@numba.njit(cache=True)
def _throw(px, pz, y0, x0, cx, cz, inside, r2):
    """One phase's darts (cx, cz): each takes its cell of (px, pz), every third
    from (y0, x0) on, where that is empty and no point round it is nearer than
    the root of r2. All in float32, as the darts are kept."""
    for i in range(cx.shape[0]):
        for j in range(cx.shape[1]):
            y, x = y0 + 3 * i, x0 + 3 * j
            if not inside[i, j] or not np.isnan(px[y, x]):
                continue
            free = True
            for dy in range(-2, 3):
                for dx in range(-2, 3):
                    if abs(dy) == 2 and abs(dx) == 2:
                        continue
                    a, b = px[y + dy, x + dx] - cx[i, j], pz[y + dy, x + dx] - cz[i, j]
                    if a * a + b * b < r2:   # an empty cell's NaN is never less
                        free = False
            if free:
                px[y, x], pz[y, x] = cx[i, j], cz[i, j]


def pick_species(species, habit, shares, hshare, x, z, rules, seed):
    """Each clump's species kind, by the ground it stands on. Among the enabled rows of the clump's
    habit, the best score wins: the biome shares under it (n x 16) weighed by
    the row's biome weights, times (1 + h_gain x its height as a share of the
    tree line), times the row's weight, times a slow noise of the row's own
    (`species_wave_m`, swing `species_noise`: patches of one species inside a
    mixed wood), times a per-clump dither (`species_dither`) so a patch's
    edge blurs over a few clumps. A habit with no enabled row takes the wood's."""
    habit = np.asarray(habit)
    kinds = np.full(len(habit), -1, np.int32)
    wood = [s for s in species if s["enabled"] and s["habit"] == HABITS["wood"]]
    amp, dith = rules["species_noise"], rules["species_dither"]
    for h in HABITS.values():
        rows = [s for s in species if s["enabled"] and s["habit"] == h] or wood
        idx = np.nonzero(habit == h)[0]
        if len(idx) == 0 or not rows:
            continue
        w = np.stack([s["biomes"] for s in rows], axis=1)          # 16 x k
        score = shares[idx] @ w + 0.02
        score *= np.maximum(1.0 + np.outer(hshare[idx], [s["h_gain"] for s in rows]), 0.05)
        score *= np.array([s["weight"] for s in rows])[None, :]
        for j, s in enumerate(rows):
            n = noise_at(seed + 100 + s["kind"], x[idx], z[idx], rules["species_wave_m"])
            score[:, j] *= 1.0 - amp * 0.5 + amp * n
            score[:, j] *= 1.0 + dith * (own(seed + 200 + s["kind"], x[idx], z[idx]) - 0.5)
        kinds[idx] = np.array([s["kind"] for s in rows])[np.argmax(score, axis=1)]
    return kinds


def lone_chance(rules, open_land, vw, vh, vm):
    """The lone clumps on open land, GATHERED (trees sprinkled evenly
    over the pasture read as stamped copies; nature
    clusters): a slow noise of its own stream (lone_wave_m) keeps them to
    parkland patches where it passes lone_cut, lone_gain times as dense
    there, and leaves the pasture between them open. lone_gain 0 is an
    even scatter."""
    base = rules["lone_chance"] * open_land
    gain = rules.get("lone_gain", 0.0)
    if gain <= 0.0:
        return base
    n = value_noise(np.random.default_rng(SEED + 17), vw, vh, rules["lone_wave_m"] / vm)
    patch = np.clip((n - rules["lone_cut"]) / max(rules["lone_soft"], 1e-3), 0, 1)
    return base * gain * patch


def value_noise(rng, w, h, wave):
    """Smooth value noise in 0..1 on a w x h grid, one lattice cell per `wave` cells."""
    gw, gh = int(w / wave) + 3, int(h / wave) + 3
    g = rng.random((gh, gw)).astype(np.float32)
    ys = np.arange(h, dtype=np.float32) / wave
    xs = np.arange(w, dtype=np.float32) / wave
    y0, x0 = np.floor(ys).astype(int), np.floor(xs).astype(int)
    fy, fx = ys - y0, xs - x0
    fy, fx = fy * fy * (3 - 2 * fy), fx * fx * (3 - 2 * fx)
    a = g[y0][:, x0]
    b = g[y0][:, x0 + 1]
    c = g[y0 + 1][:, x0]
    d = g[y0 + 1][:, x0 + 1]
    top = a + (b - a) * fx[None, :]
    bot = c + (d - c) * fx[None, :]
    return top + (bot - top) * fy[:, None]


def riparian(courses, ok, run, seed, rules, vm):
    """BANKSIDE trees (without them the rivers read as ribbons laid on
    the land): a row of clumps along each bank, `riparian_gap_m` out from the
    water's edge and scattered over `riparian_band_m`, offered every
    `riparian_spacing_m` along the course and kept with `riparian_chance` in
    runs (a slow noise, as the hedgerows) — the line of alders and willows
    that shows a river from the air long before its water does. `courses`
    is [(points in metres of the pack frame, widths)], `ok` the cells a
    clump may stand on. Returns the clumps' (x, z) in metres."""
    sp, gap, band = rules["riparian_spacing_m"], rules["riparian_gap_m"], rules["riparian_band_m"]
    out = []
    h, w = ok.shape
    for pts, widths in courses:
        pts = np.asarray(pts, np.float64)
        seg = np.hypot(*np.diff(pts, axis=0).T)
        s = np.concatenate([[0.0], np.cumsum(seg)])
        if s[-1] <= sp:
            continue
        t = np.arange(sp * 0.5, s[-1], sp)
        px, pz = np.interp(t, s, pts[:, 0]), np.interp(t, s, pts[:, 1])
        wl = np.interp(t, s, widths)
        dx, dz = np.gradient(px), np.gradient(pz)
        ln = np.maximum(np.hypot(dx, dz), 1e-6)
        nx, nz = -dz / ln, dx / ln
        for n, side in enumerate((-1.0, 1.0)):
            r_off, r_along, r_keep = (own(seed + 3 * n + i, px, pz) for i in range(3))
            off = wl * 0.5 + gap + r_off * band
            along = (r_along - 0.5) * sp * 0.6
            x = px + side * nx * off + dx / ln * along
            z = pz + side * nz * off + dz / ln * along
            xi = np.clip((x / vm).astype(int), 0, w - 1)
            zi = np.clip((z / vm).astype(int), 0, h - 1)
            keep = ok[zi, xi] & (r_keep < rules["riparian_chance"]
                                 * np.clip((run[zi, xi] - 0.3) / 0.3, 0, 1))
            out.append(np.stack([x[keep], z[keep]], axis=1))
    return np.concatenate(out) if out else np.zeros((0, 2))


def bilinear(a, x, y):
    """`a` (h x w) sampled bilinearly at the float cells (x, y)."""
    h, w = a.shape
    x0 = np.clip(np.floor(x).astype(int), 0, w - 2)
    y0 = np.clip(np.floor(y).astype(int), 0, h - 2)
    tx, ty = np.clip(x - x0, 0, 1), np.clip(y - y0, 0, 1)
    return (a[y0, x0] * (1 - tx) * (1 - ty) + a[y0, x0 + 1] * tx * (1 - ty)
            + a[y0 + 1, x0] * (1 - tx) * ty + a[y0 + 1, x0 + 1] * tx * ty)


def resample(line, spacing, phase):
    """Points every `spacing` along a polyline (n x 2, metres), the first at
    `phase` x spacing, and the line's unit tangent at each."""
    seg = np.hypot(*np.diff(line, axis=0).T)
    s = np.concatenate([[0.0], np.cumsum(seg)])
    if s[-1] < spacing * 0.5:
        return np.zeros((0, 2)), np.zeros((0, 2))
    t = np.arange(phase * spacing, s[-1], spacing)
    p = np.stack([np.interp(t, s, line[:, 0]), np.interp(t, s, line[:, 1])], axis=1)
    i = np.clip(np.searchsorted(s, t) - 1, 0, len(seg) - 1)
    d = (line[i + 1] - line[i]) / np.maximum(seg[i], 1e-6)[:, None]
    return p, d


def hedge_line_points(sd, vm, spacing, seed):
    """The hedgerow's clumps: every
    `spacing` metres along each hedge line of bake_world's hedge_lines.png
    (`sd`: h x w x levels, signed metres per level), as (x, z, yaw) in metres
    — the zero contours of each level, resampled evenly, a line that a lower
    level already draws (a croft against the pasture is every level's edge)
    kept once. yaw turns a clump's local x along the line
    (Basis(UP, yaw) * X = (cos, 0, -sin))."""
    from skimage.measure import find_contours
    xs, zs, yaws = [], [], []
    for c in range(sd.shape[2]):
        for line in find_contours(sd[..., c], 0.0):
            pts = line[:, ::-1] * vm            # (row, col) -> (x, z) metres
            p, d = resample(pts, spacing, float(own(seed, *pts[0])))
            if len(p) == 0:
                continue
            keep = np.ones(len(p), bool)
            for j in range(c):
                keep &= np.abs(bilinear(sd[..., j], p[:, 0] / vm, p[:, 1] / vm)) > spacing * 0.5
            xs.append(p[keep, 0])
            zs.append(p[keep, 1])
            yaws.append(np.arctan2(-d[keep, 1], d[keep, 0]))
    if not xs:
        return np.zeros(0), np.zeros(0), np.zeros(0)
    return np.concatenate(xs), np.concatenate(zs), np.concatenate(yaws)


def lane_points(roads_m, spacing, off_m, seed):
    """Both verges of each lane (polylines in metres), `off_m` out from its
    middle, every `spacing` metres, as (x, z, yaw)."""
    xs, zs, yaws = [], [], []
    for line in roads_m:
        line = np.asarray(line, np.float64)
        if len(line) < 2:
            continue
        p, d = resample(line, spacing, float(own(seed, *line[0])))
        if len(p) == 0:
            continue
        n = np.stack([-d[:, 1], d[:, 0]], axis=1)
        for side in (-1.0, 1.0):
            q = p + side * off_m * n
            xs.append(q[:, 0])
            zs.append(q[:, 1])
            yaws.append(np.arctan2(-d[:, 1], d[:, 0]))
    if not xs:
        return np.zeros(0), np.zeros(0), np.zeros(0)
    return np.concatenate(xs), np.concatenate(zs), np.concatenate(yaws)


def garden_spots(rows, types, rules):
    """Where the trees of the walled gardens among `rows` (houses.csv's) stand: an (n, 2) array of world
    metres, garden_trees to a garden, in its back corners first, garden_tree_in_m inside its walls."""
    out = []
    for r in rows:
        if r["type"] != GARDEN:
            continue
        hd, hw = taken_ground.half_extents(types[GARDEN])
        (fx, fz), (ax, az) = taken_ground.axes(float(r["yaw_deg"]))
        inset = rules["garden_tree_in_m"]
        corners = [(-1, -1), (-1, 1), (1, -1), (1, 1)][:int(rules["garden_trees"])]
        out += [(float(r["x_m"]) + a * (hd - inset) * fx + c * (hw - inset) * ax,
                 float(r["z_m"]) + a * (hd - inset) * fz + c * (hw - inset) * az) for a, c in corners]
    return np.array(out, np.float64).reshape(-1, 2)


def main(argv=None):
    ap = argparse.ArgumentParser()
    ap.add_argument("--map", default="")
    MAP = ap.parse_args(argv).map or default_pack()
    OUT = os.path.join(map3d_dir(MAP), "bake")
    PACK = os.path.join(ROOT, "assets", "maps", MAP)
    rules, biome = load_rules()
    species = load_species()
    world = json.load(open(os.path.join(OUT, "world.json")))
    vm = float(world["vertex_m"])
    vw, vh = world["vertices"]
    fw, fh = world["padded"]
    ox, oz = world["pack_origin"]
    cx, cz = world["import_corner"]
    sea_y = float(world["sea_y"])
    m_per_px = float(world["m_per_px"])
    rng = np.random.default_rng(SEED)

    # the ground at vertex resolution, cut back to the pack's own frame: the
    # raw float32 grid when it is as new as the committed half-float copy
    # (bake_world writes both; only the copy is committed, so a checkout that
    # did not bake the world reads the copy, ~1 m)
    raw, half = os.path.join(OUT, "height.r32"), os.path.join(OUT, "height_war.r16")
    if os.path.exists(raw) and (not os.path.exists(half) or os.path.getmtime(raw) >= os.path.getmtime(half)):
        hp = np.fromfile(raw, dtype=np.float32).reshape(fh, fw)
        px0 = int(round((ox - cx) / vm))
        pz0 = int(round((oz - cz) / vm))
        height = np.array(hp[pz0:pz0 + vh, px0:px0 + vw])
        del hp
    else:
        height = np.fromfile(half, dtype=np.float16).reshape(vh, vw).astype(np.float32)
    gy, gx = np.gradient(height, vm)
    slope = np.hypot(gx, gy)
    del gx, gy
    top = float(height.max())

    # each biome's woodedness at vertex resolution; the shares themselves are
    # kept at their own resolution for the species pick
    ws = [np.asarray(Image.open(os.path.join(PACK, f"world_biome_weights_{n}.png")).convert("RGBA"),
                     dtype=np.float32) for n in range(4)]
    wts = np.concatenate(ws, axis=2)
    total = wts.sum(axis=2)
    safe = np.where(total > 0, total, 1.0)
    shares = wts / safe[..., None]
    dens = np.zeros(total.shape, np.float32)
    for bid, d in biome.items():
        dens += shares[..., bid - 1] * d
    open_land = shares[..., 2] + shares[..., 3]   # savanna, grassland
    # ...and the open high ground — heath, hills, mountains — where the lone
    # pines, boulders and heather stand
    open_land = open_land + rules.get("lone_upland", 0.0) * (shares[..., 9] + shares[..., 12] + shares[..., 13])
    to_v = lambda a: np.asarray(Image.fromarray(a.astype(np.float32)).resize((vw, vh), Image.BILINEAR))
    dens, open_land = to_v(dens), to_v(open_land)
    del wts, ws, total, safe

    # never here: water, sown fields, roads, rivers, settlements, cliffs, snow
    bad = height < sea_y + rules["min_above_sea_m"]
    bad |= slope > rules["max_slope"]
    bad |= height > top * rules["max_height_share"]
    fm = np.asarray(Image.open(os.path.join(OUT, "fields.png")).convert("RGB"), dtype=np.uint8)
    step = vw // fm.shape[1] if fm.shape[1] else 2
    sown = fm.min(axis=2) < 250
    sown_v = np.repeat(np.repeat(sown, step, axis=0), step, axis=1)[:vh, :vw]
    sown_mask = np.zeros_like(bad)
    sown_mask[:sown_v.shape[0], :sown_v.shape[1]] = sown_v
    del fm, sown, sown_v
    # the settled ground round each village (bake_world's settled.png): the
    # woods give way to its crofts, fields and meadows, and thin on its pasture
    settled = np.zeros(bad.shape, np.float32)
    sp_path = os.path.join(OUT, "settled.png")
    if os.path.exists(sp_path):
        sm = np.asarray(Image.open(sp_path).convert("L"), dtype=np.float32) / 255.0
        sv = np.repeat(np.repeat(sm, step, axis=0), step, axis=1)[:vh, :vw]
        settled[:sv.shape[0], :sv.shape[1]] = sv
        del sm, sv
    ground = taken_ground.TakenGround()
    rivers = json.load(open(os.path.join(OUT, "rivers.json")))["rivers"]
    routes = taken_ground.drawn_routes(os.path.join(ROOT, "data", "maps", MAP, "geography", "routes.csv"),
                                       (ox, oz), m_per_px, data_index.balance())
    taken_ground.add_ways(ground, routes, rivers)
    types = house_types()
    with open(os.path.join(OUT, "houses.csv")) as f:
        house_rows = list(csv.DictReader(f))
    for r in house_rows:
        taken_ground.add_building(ground, r, types)
    ground = ground.at(ox, oz)   # read in metres from the pack's own corner, as the clumps are

    def off(kind, x, z, gap):
        """Whether each spot keeps `gap` metres from everything of `kind`."""
        return ground.distances(kind, np.stack([x, z], axis=1), gap) >= gap
    bank_ok = ~bad   # the bankside rows' ground: everything else's "never" holds
    # a HEDGE's own "never": a croft's hedge stands by the houses, a lane's on
    # its verge, a hedge on a bank steeper than a wood would take, so it keeps
    # its own, shorter distances
    ground_bad = (height < sea_y + rules["min_above_sea_m"]) | (slope > rules["hedge_max_slope"]) \
        | (height > top * rules["max_height_share"])

    def hedge_ok(x, z):
        xi_ = np.clip((x / vm).astype(int), 0, vw - 1)
        zi_ = np.clip((z / vm).astype(int), 0, vh - 1)
        return ~ground_bad[zi_, xi_] & off(BUILDING, x, z, rules["hedge_house_clear_m"]) \
            & off(ROAD, x, z, rules["hedge_road_clear_m"]) & off(RIVER, x, z, rules["riparian_gap_m"] * 0.5)

    # groves: a slow noise swings the woodedness so woods gather and open up
    grove = value_noise(rng, vw, vh, rules["grove_wave_m"] / vm) * 0.65 \
        + value_noise(rng, vw, vh, rules["grove_wave_m"] * 0.3 / vm) * 0.35
    chance = dens * np.clip(1.0 + rules["grove_gain"] * (grove - 0.5) * 2.0, 0, 2)
    chance *= 1.0 + rules["fray_gain"] * (value_noise(np.random.default_rng(SEED + 11), vw, vh,
                                                     rules["fray_wave_m"] / vm) - 0.5) * 2.0
    # the settled ground thins the woods BEFORE the edge squeeze, so what is
    # left still gathers into woods with edges, never a scatter
    chance *= 1.0 - rules["settled_clear"] * settled
    # a wood has an edge: squeeze the chance toward 0 or 1 round its middle
    e = rules["edge_sharp"]
    chance = np.clip((chance - 0.5) * e + 0.5, 0, 1) * (dens > 0.02)
    # ...never a carpet inside it: capped, and opened by glades (a finer
    # noise, so the woods are not too dense)
    glade = value_noise(np.random.default_rng(SEED + 13), vw, vh, rules["glade_wave_m"] / vm)
    chance *= rules["wood_cap"] * (1.0 - rules["glade_depth"] * np.clip(
        (glade - rules["glade_cut"]) / max(rules["glade_soft"], 1e-3), 0, 1))
    del glade
    chance = np.maximum(chance, lone_chance(rules, open_land, vw, vh, vm))
    chance[bad] = 0.0
    chance[sown_mask & (chance < rules["sown_keep_chance"])] = 0.0

    # candidates: a blue-noise set, no two nearer than a clump's footprint
    pts = poisson_disk(vw * vm, vh * vm, rules["poisson_r_m"], rng, rules["poisson_trials"])
    X, Z = pts[:, 0], pts[:, 1]
    del pts
    xi = np.clip((X / vm).astype(int), 0, vw - 1)
    zi = np.clip((Z / vm).astype(int), 0, vh - 1)
    c = chance[zi, xi]
    keep = rng.random(c.shape) < c
    for kind, key in ((ROAD, "road_clear_m"), (RIVER, "river_clear_m"), (BUILDING, "house_clear_m")):
        keep[keep] = off(kind, X[keep], Z[keep], rules[key])
    X, Z, xi, zi = X[keep], Z[keep], xi[keep], zi[keep]
    # HEDGES where history put them: along bake_world's hedge_lines.png — round
    # the crofts, the open field's outside, the meadows — a CONTINUOUS row of
    # hedge bushes (habit hedgerow, a row of cards turned along the line),
    # broken only in gateways and short gaps (hedge_run_m below
    # hedge_gap_cut), a hedge tree standing out of it every hedge_tree_every_m;
    # the closes inside the crofts on field_edges.png; both verges of
    # the lanes within a village's reach.
    hedge = np.zeros(len(X), bool)
    bank = np.zeros(len(X), bool)
    row = np.zeros(len(X), bool)
    yaw_of = np.full(len(X), np.nan)
    hp = os.path.join(OUT, "hedge_lines.png")
    if rules.get("hedge_line_spacing_m", 0.0) > 0.0 and os.path.exists(hp):
        hm = np.asarray(Image.open(hp).convert("RGBA"), dtype=np.float32)
        sd = (hm[..., :3] - EDGE_ZERO) / EDGE_PER_M
        rank = np.round(hm[..., 3] / 85.0).astype(np.int8)   # bake_world HEDGE_RANK_BYTE
        del hm
        runs = value_noise(np.random.default_rng(SEED + 32), vw, vh, rules["hedge_run_m"] / vm)
        sp = rules["hedge_line_spacing_m"]
        hx, hz, hyaw = hedge_line_points(sd, vm, sp, SEED + 31)
        infield_sd = sd[..., 0].copy()   # bake_world.hedge_map R: the in-field, inside positive
        del sd
        # the closes inside the crofts: short hedges along their own edges
        em = np.asarray(Image.open(os.path.join(OUT, "field_edges.png")), dtype=np.float32)
        csp = rules["hedge_spacing_m"]
        cx_, cz_ = np.meshgrid(np.arange(csp * 0.5, vw * vm, csp), np.arange(csp * 0.5, vh * vm, csp))
        cx_, cz_ = ((cx_ + (own(SEED + 33, cx_, cz_) - 0.5) * csp).ravel(),
                    (cz_ + (own(SEED + 34, cx_, cz_) - 0.5) * csp).ravel())
        dm = (bilinear(em, cx_ / vm, cz_ / vm) - EDGE_ZERO) / EDGE_PER_M
        close = (rank[np.clip((cz_ / vm).astype(int), 0, vh - 1), np.clip((cx_ / vm).astype(int), 0, vw - 1)] == 3) \
            & (dm >= 0.0) & (dm < rules["hedge_band_m"]) & (own(SEED + 35, cx_, cz_) < rules["hedge_chance"])
        hx, hz = np.concatenate([hx, cx_[close]]), np.concatenate([hz, cz_[close]])
        hyaw = np.concatenate([hyaw, own(SEED + 36, cx_[close], cz_[close]) * 2 * np.pi])
        del em, cx_, cz_, dm, close
        # the lanes' verges within a village's reach (never in the built ground)
        lx = lz = lyaw = np.zeros(0)
        if rules.get("lane_hedge_chance", 0.0) > 0.0:
            parts = [lane_points([line - (ox, oz)], sp, half + rules["lane_hedge_off_m"], SEED + 37)
                     for _group, line, half in routes]
            if parts:
                lx, lz, lyaw = (np.concatenate([q[i] for q in parts]) for i in range(3))
            lxi = np.clip((lx / vm).astype(int), 0, vw - 1)
            lzi = np.clip((lz / vm).astype(int), 0, vh - 1)
            # ...outside the in-field: a lane through the open field runs unhedged
            lane = (settled[lzi, lxi] > 0.0) & (bilinear(infield_sd, lx / vm, lz / vm) < 0.0) \
                & (own(SEED + 38, lx, lz) < rules["lane_hedge_chance"])
            lx, lz, lyaw = lx[lane], lz[lane], lyaw[lane]
        hx, hz, hyaw = np.concatenate([hx, lx]), np.concatenate([hz, lz]), np.concatenate([hyaw, lyaw])
        hxi = np.clip((hx / vm).astype(int), 0, vw - 1)
        hzi = np.clip((hz / vm).astype(int), 0, vh - 1)
        gap = np.clip((runs[hzi, hxi] - rules["hedge_gap_cut"]) / 0.1, 0, 1)
        take = (own(SEED + 39, hx, hz) < gap) & hedge_ok(hx, hz)
        # a hedge tree out of the row now and then; the rest the row itself
        tree = own(SEED + 40, hx, hz) < sp / max(rules["hedge_tree_every_m"], sp)
        hx, hz, hyaw, hxi, hzi, tree = hx[take], hz[take], hyaw[take], hxi[take], hzi[take], tree[take]
        X, Z = np.concatenate([X, hx]), np.concatenate([Z, hz])
        xi, zi = np.concatenate([xi, hxi]), np.concatenate([zi, hzi])
        hedge = np.concatenate([hedge, np.ones(len(hx), bool)])
        bank = np.concatenate([bank, np.zeros(len(hx), bool)])
        row = np.concatenate([row, ~tree])
        yaw_of = np.concatenate([yaw_of, np.where(tree, np.nan, hyaw)])
        print("bake_trees: hedges — %d row clumps (~%.0f km of hedge), %d hedge trees" % (
            int((~tree).sum()), (~tree).sum() * sp / 1000.0, int(tree.sum())))
        del runs, rank, infield_sd, hx, hz, hyaw, hxi, hzi, take, tree
    # BANKSIDE rows along every river (their own stream)
    if rules.get("riparian_chance", 0.0) > 0.0:
        rrun = value_noise(np.random.default_rng(SEED + 42), vw, vh, rules["riparian_run_m"] / vm)
        courses = [(np.array(r["points"], np.float64)[:, :2] - (ox, oz), np.array(r["points"], np.float64)[:, 3])
                   for r in rivers]
        rip = riparian(courses, bank_ok, rrun, SEED + 50, rules, vm)
        rip = rip[off(RIVER, rip[:, 0], rip[:, 1], rules["riparian_gap_m"] * 0.5)
                  & off(ROAD, rip[:, 0], rip[:, 1], rules["road_clear_m"])
                  & off(BUILDING, rip[:, 0], rip[:, 1], rules["house_clear_m"])]
        del rrun
        rxi = np.clip((rip[:, 0] / vm).astype(int), 0, vw - 1)
        rzi = np.clip((rip[:, 1] / vm).astype(int), 0, vh - 1)
        X, Z = np.concatenate([X, rip[:, 0]]), np.concatenate([Z, rip[:, 1]])
        xi, zi = np.concatenate([xi, rxi]), np.concatenate([zi, rzi])
        hedge = np.concatenate([hedge, np.ones(len(rip), bool)])
        bank = np.concatenate([bank, np.ones(len(rip), bool)])
        row = np.concatenate([row, np.zeros(len(rip), bool)])
        yaw_of = np.concatenate([yaw_of, np.full(len(rip), np.nan)])
        print("bake_trees: %d bankside clumps" % len(rip))
    # a walled garden's own trees: one tree each, of the species of habit `garden`, kept small (no model
    # has trees of its own)
    plot = garden_spots(house_rows, types, rules) - (ox, oz)
    garden = np.concatenate([np.zeros(len(X), bool), np.ones(len(plot), bool)])
    X, Z = np.concatenate([X, plot[:, 0]]), np.concatenate([Z, plot[:, 1]])
    xi = np.concatenate([xi, np.clip((plot[:, 0] / vm).astype(int), 0, vw - 1)])
    zi = np.concatenate([zi, np.clip((plot[:, 1] / vm).astype(int), 0, vh - 1)])
    hedge = np.concatenate([hedge, np.ones(len(plot), bool)])
    bank, row = np.concatenate([bank, np.zeros(len(plot), bool)]), np.concatenate([row, np.zeros(len(plot), bool)])
    yaw_of = np.concatenate([yaw_of, np.full(len(plot), np.nan)])
    print("bake_trees: %d garden trees" % len(plot))
    # the ground's height under the clump, bilinear
    fx, fz = X / vm, Z / vm
    x0 = np.clip(np.floor(fx).astype(int), 0, vw - 2)
    z0 = np.clip(np.floor(fz).astype(int), 0, vh - 2)
    tx, tz = fx - x0, fz - z0
    y = (height[z0, x0] * (1 - tx) * (1 - tz) + height[z0, x0 + 1] * tx * (1 - tz)
         + height[z0 + 1, x0] * (1 - tx) * tz + height[z0 + 1, x0 + 1] * tx * tz)
    # the species by the ground under each clump: its habit first (a garden's
    # tree, a bank row, a hedgerow, a lone clump on open land, else a wood)
    habit = np.where(bank, HABITS["bank"], np.where(row, HABITS["hedgerow"], np.where(hedge, HABITS["hedge"],
                     np.where(dens[zi, xi] < 0.05, HABITS["lone"], HABITS["wood"]))))
    habit = np.where(garden, HABITS["garden"], habit)
    sh_h, sh_w = shares.shape[:2]
    bx = np.clip((X / (vw * vm) * sh_w).astype(int), 0, sh_w - 1)
    bz = np.clip((Z / (vh * vm) * sh_h).astype(int), 0, sh_h - 1)
    line = top * rules["max_height_share"]
    hshare = np.clip((y - sea_y) / max(line - sea_y, 1.0), 0, 1)
    kind = pick_species(species, habit, shares[bz, bx].reshape(len(X), 16), hshare, X, Z, rules, SEED + 7)
    del shares
    # the mask tested the vertex a clump fell in; its own spot, between four
    # vertices, can still dip under the water at a shore — the last word is
    # the ground under the clump itself
    dry = y >= sea_y + rules["min_above_sea_m"]
    X, Z, y, kind, xi, zi, hedge, bank = X[dry], Z[dry], y[dry], kind[dry], xi[dry], zi[dry], hedge[dry], bank[dry]
    row, yaw_of, garden = row[dry], yaw_of[dry], garden[dry]
    yaw = own(SEED + 60, X, Z) * 2 * np.pi
    # a hedgerow's row of cards turned along its line (Map3DTreeCards: a row species' crowns lie along x)
    yaw = np.where(np.isnan(yaw_of), yaw, yaw_of)
    scale = rules["scale_min"] + (rules["scale_max"] - rules["scale_min"]) * own(SEED + 61, X, Z)
    scale = np.where(hedge, scale * np.where(bank, rules["riparian_scale"], rules["hedge_scale"]), scale)
    # a hedge is kept to one height: its row's scale varies little
    scale = np.where(row, rules["hedgerow_scale"] * (0.85 + 0.3 * own(SEED + 62, X, Z)), scale)
    scale = np.where(garden, rules["garden_tree_scale"] * (0.8 + 0.2 * own(SEED + 63, X, Z)), scale)
    rows = np.stack([X + ox, y, Z + oz, yaw, scale, kind.astype(np.float32)], axis=1).astype(np.float32)
    rows.tofile(os.path.join(OUT, "trees.bin"))
    # the woods' canopy for the ground shader (Map3DGroundTint): one texel per
    # WOOD_MAP_STEP vertices from the pack's own corner, R the share of the
    # texel under a clump's crowns, G the conifer share — what carries the
    # wood where no tree is drawn (far out) and darkens the floor under it
    step = WOOD_MAP_STEP
    ww, wh = vw // step, vh // step
    cover = np.zeros((wh, ww), np.float32)
    con = np.zeros((wh, ww), np.float32)
    tx = np.clip(((X / vm) / step).astype(int), 0, ww - 1)
    tz = np.clip(((Z / vm) / step).astype(int), 0, wh - 1)
    # a clump's crowns cover its crowns' discs, at most its footprint's
    by_kind = {s["kind"]: s for s in species}
    cr = rules["crown_r_m"]
    reach = np.array([np.sqrt(min(by_kind[k]["crowns"] * cr * cr, (by_kind[k]["spread_m"] + cr) ** 2))
                      * by_kind[k]["size"] for k in range(max(by_kind) + 1)])
    conifer = np.array([by_kind[k]["conifer"] for k in range(max(by_kind) + 1)])
    area = (reach[kind] * scale) ** 2 * np.pi / (step * vm) ** 2
    # a hedge's row is a few metres wide: smeared over a 40 m texel and drawn as
    # canopy far out it would read as a dark ink line round the fields at the opening
    # zoom, so it counts hedgerow_canopy of itself —
    # and so do the hedge trees standing out of it (blurred over the
    # texels they would join into the same line); the bankside rows keep theirs
    area = np.where(hedge & ~bank, area * rules.get("hedgerow_canopy", 1.0), area)
    np.add.at(cover, (tz, tx), area)
    np.add.at(con, (tz, tx), area * conifer[kind])
    blur = max(int(rules["canopy_blur_texels"]), 0)
    if blur:
        k = np.ones(2 * blur + 1, np.float32) / (2 * blur + 1)
        for a in (cover, con):
            a[:] = np.apply_along_axis(lambda r: np.convolve(r, k, "same"), 1, a)
            a[:] = np.apply_along_axis(lambda r: np.convolve(r, k, "same"), 0, a)
    share = np.where(cover > 1e-4, con / np.maximum(cover, 1e-4), 0)
    # the canopy as seen from above closes over the gaps between crowns:
    # what carries the wood once no tree is drawn (the height gate)
    cover *= rules.get("canopy_gain", 1.0)
    img = np.zeros((wh, ww, 4), np.uint8)
    img[..., 0] = np.round(np.clip(cover, 0, 1) * 255)
    img[..., 1] = np.round(np.clip(share, 0, 1) * 255)
    img[..., 3] = 255
    Image.fromarray(img, "RGBA").save(os.path.join(OUT, "woods.png"))
    counts = {s["name"]: int((kind == s["kind"]).sum()) for s in species if s["enabled"]}
    crowns = int(sum(by_kind[k]["crowns"] * n for k, n in zip(*np.unique(kind, return_counts=True))))
    print("bake_trees: %d clumps, %d crowns %s" % (len(rows), crowns, json.dumps(counts)))
    bake_inputs.stamp("trees", MAP)


if __name__ == "__main__":
    main()
