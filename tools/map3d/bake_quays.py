"""The stone quays: where a town's own ground meets the sea or a river, inside its wall or without
one, its bank is a wall along the water (docs/design/ART_DIRECTION.md). Reads the finished bake
(houses.csv, rivers.json, height_war.r16, world.json) and writes bake/quays.csv, one stage a row:
burg_code, top_m (its walk's height), points ("x z y|x z y", metres from the settlement's point,
y the water's height there; the water on the right of the way). Rules: data/screens/map3d/map3d_bake.csv's quay_*.

  python3 tools/map3d/bake_quays.py [--map ID] [--only CODE,CODE]
"""
import argparse
import csv
import json
import math
import os
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
from packs import default_pack, map3d_dir  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
GRID_M = 4.0       # the water round a town is looked at this finely
WALLS = ("wall", "wall_gate")
AFLOAT = ("cog", "fishing_boat", "pier", "pier_cliff", "pier_stair")


class Water:
    """Where the water round one town lies: 1 on it, 0 on land, eased between."""

    def __init__(self, box, height, corner, vertex_m, sea_y, rivers, ease_m):
        self.x0, self.z0, self.sea_y = box[0], box[1], sea_y
        nx, nz = (int((box[i + 2] - box[i]) / GRID_M) + 1 for i in (0, 1))
        xs, zs = self.x0 + np.arange(nx) * GRID_M, self.z0 + np.arange(nz) * GRID_M
        gx, gz = np.meshgrid((xs - corner[0]) / vertex_m, (zs - corner[1]) / vertex_m)
        ix = np.clip(gx.astype(int), 0, height.shape[1] - 2)
        iz = np.clip(gz.astype(int), 0, height.shape[0] - 2)
        fx, fz = gx - ix, gz - iz
        ground = (height[iz, ix] * (1 - fx) + height[iz, ix + 1] * fx) * (1 - fz) \
            + (height[iz + 1, ix] * (1 - fx) + height[iz + 1, ix + 1] * fx) * fz
        self.ground = ground
        wet = ground <= sea_y + 0.05
        self.level = np.full(wet.shape, sea_y)
        px, pz = np.meshgrid(xs, zs)
        near = np.full(wet.shape, np.inf)
        for r in rivers:
            p = np.asarray(r["points"], float)
            if p[:, 0].max() < xs[0] - 100 or p[:, 0].min() > xs[-1] + 100 or \
                    p[:, 1].max() < zs[0] - 100 or p[:, 1].min() > zs[-1] + 100:
                continue
            for a, b in zip(p[:-1], p[1:]):
                if min(a[0], b[0]) > xs[-1] + 100 or max(a[0], b[0]) < xs[0] - 100 or \
                        min(a[1], b[1]) > zs[-1] + 100 or max(a[1], b[1]) < zs[0] - 100:
                    continue
                dx, dz = b[0] - a[0], b[1] - a[1]
                t = np.clip(((px - a[0]) * dx + (pz - a[1]) * dz) / max(dx * dx + dz * dz, 1e-9), 0, 1)
                d = np.hypot(px - a[0] - t * dx, pz - a[1] - t * dz) - 0.5 * (a[3] + t * (b[3] - a[3]))
                closer = d < near
                near = np.where(closer, d, near)
                self.level = np.where(closer & (d < 30.0) & ~wet, a[2] + t * (b[2] - a[2]), self.level)
        soft = (wet | (near <= 0.0)).astype(float)
        self.wet = soft > 0.5
        r = max(int(round(ease_m / GRID_M)), 1)
        kernel = np.ones(2 * r + 1) / (2 * r + 1)
        for _ in range(2):
            for axis in (0, 1):
                pad = [(r, r) if i == axis else (0, 0) for i in (0, 1)]
                soft = np.apply_along_axis(np.convolve, axis, np.pad(soft, pad, mode="edge"), kernel, "valid")
        self.soft = soft

    def cell(self, x, z):
        return (int(np.clip(round((z - self.z0) / GRID_M), 0, self.wet.shape[0] - 1)),
                int(np.clip(round((x - self.x0) / GRID_M), 0, self.wet.shape[1] - 1)))

    def shores(self):
        """The lines between land and water, the water on the right of the way."""
        s = self.soft - 0.5
        joined = {}

        def cut(a, b):
            (i, j), (m, n) = a, b
            t = s[i, j] / (s[i, j] - s[m, n])
            return (self.x0 + (j + t * (n - j)) * GRID_M, self.z0 + (i + t * (m - i)) * GRID_M)
        for i, j in zip(*np.nonzero((np.minimum.reduce([s[:-1, :-1], s[1:, :-1], s[:-1, 1:], s[1:, 1:]]) < 0)
                                    & (np.maximum.reduce([s[:-1, :-1], s[1:, :-1], s[:-1, 1:], s[1:, 1:]]) >= 0))):
            ring = [(i, j), (i, j + 1), (i + 1, j + 1), (i + 1, j)]
            # each crossing on its own grid edge, named so that the next cell finds it
            into, out = [], []
            for a, b in zip(ring, ring[1:] + ring[:1]):
                if (s[a] >= 0) != (s[b] >= 0):
                    (out if s[a] >= 0 else into).append((tuple(sorted((a, b))), cut(a, b)))
            for a, b in zip(into, out):
                joined[b[0]] = (a[0], b[1])
                joined.setdefault(a[0], (None, a[1]))
        lines, heads = [], set(joined) - {v[0] for v in joined.values()}
        left = dict(joined)
        for head in sorted(heads) + sorted(joined):
            line = []
            while head in left:
                head, p = left.pop(head)
                line.append(p)
            if len(line) > 1:
                lines.append(np.asarray(line))
        for k, line in enumerate(lines):
            m = len(line) // 2
            d = line[m] - line[m - 1]
            d /= max(np.hypot(*d), 1e-9)
            right = line[m] + np.array([-d[1], d[0]]) * 10.0   # x east, z south: the right hand
            if self.soft[self.cell(*right)] < 0.5:
                lines[k] = line[::-1]
        return lines


def _apart(p, a, b):
    d = b - a
    t = np.clip(np.dot(p - a, d) / max(np.dot(d, d), 1e-9), 0, 1)
    return float(np.hypot(*(p - a - t * d)))


def _simple(line, tol):
    """`line` with no more points than keep it within `tol` metres."""
    if len(line) < 3:
        return line
    far = [_apart(p, line[0], line[-1]) for p in line]
    k = int(np.argmax(far))
    if far[k] <= tol:
        return line[[0, -1]]
    return np.vstack([_simple(line[:k + 1], tol)[:-1], _simple(line[k:], tol)])


def _cross(a, b, c, d):
    def side(p, q, r):
        return (q[0] - p[0]) * (r[1] - p[1]) - (q[1] - p[1]) * (r[0] - p[0])
    return side(a, b, c) * side(a, b, d) < 0 and side(c, d, a) * side(c, d, b) < 0


def quays(rows, water, rules, wall_m):
    """The stages of one town's quays: [(top, points (x, z, the water's height))]. `rows`: its houses.csv rows."""
    homes = np.array([(r["x_m"], r["z_m"]) for r in rows if not r["type"].startswith("wall") and r["type"] not in AFLOAT])
    piers = [np.array((r["x_m"], r["z_m"])) for r in rows if r["type"].startswith("pier")]
    walls = []
    for r in rows:
        if r["type"] in WALLS:
            yaw, half = math.radians(r["yaw_deg"]), 0.5 * wall_m * r["stretch"]
            along = np.array((math.cos(yaw), -math.sin(yaw))) * half
            at = np.array((r["x_m"], r["z_m"]))
            walls.append((at - along, at + along))
    reach, out = rules["quay_reach_m"], []

    def fronts(p):
        """Whether a building of this bank, on this side of the wall, stands behind `p`."""
        far = np.hypot(*(homes - p).T)
        for k in np.argsort(far)[:6]:
            if far[k] > reach:
                return False
            way = homes[k] - p
            if any(water.wet[water.cell(*(p + way * t))] for t in np.arange(12.0, far[k], GRID_M) / far[k]):
                continue
            if not any(_cross(p, homes[k], a, b) for a, b in walls):
                return True
        return False

    for line in water.shores():
        far = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(line, axis=0).T))])
        n = max(int(far[-1] / 6.0), 1)
        at = np.linspace(0, far[-1], n + 1)
        line = np.stack([np.interp(at, far, line[:, c]) for c in (0, 1)], axis=1)
        built = np.array([fronts(p) for p in line])
        ahead = np.gradient(line, axis=0)
        inland = line + np.stack([ahead[:, 1], -ahead[:, 0]], axis=1) / np.maximum(np.hypot(*ahead.T), 1e-9)[:, None] * 14.0
        hangs = np.array([water.level[water.cell(*p)] - water.ground[water.cell(*q)] > rules["quay_hang_m"] for p, q in zip(line, inland)])
        if (built & hangs).any():
            print("bake_quays: %s: the water stands over the bank along %.0f m; no quay there" % (rows[0]["burg_code"], 6.0 * (built & hangs).sum()))
        built &= ~hangs

        def runs(mask):
            edge = np.flatnonzero(np.diff(np.concatenate([[0], mask.astype(int), [0]])))
            return list(zip(edge[::2], edge[1::2]))
        for a, b in runs(~built):
            if a > 0 and b < len(line) and (b - a) * 6.0 < rules["quay_gap_m"]:
                built[a:b] = ~hangs[a:b]
        for a, b in runs(built.copy()):
            if (b - a) * 6.0 < rules["quay_min_m"]:
                continue
            # on to where the wall comes down to the water
            for step in (-1, 1):
                end = a if step < 0 else b - 1
                for k in range(1, int(rules["quay_end_m"] / 6.0)):
                    q = end + step * k
                    if not 0 <= q < len(line):
                        break
                    if any(_apart(line[q], *w) < 9.0 for w in walls):
                        a, b = (q, b) if step < 0 else (a, q + 1)
                        break
            part = line[a:b]
            level = np.array([water.level[water.cell(*p)] for p in part])
            # one level walk as long as the water under it falls no more than quay_fall_m
            starts = [0]
            for i in range(1, len(part)):
                own = level[starts[-1]:i + 1]
                if own.max() - own.min() > rules["quay_fall_m"]:
                    starts.append(i - 1)
            for i, j in zip(starts, starts[1:] + [len(part) - 1]):
                if j <= i:
                    continue
                course = rules["quay_course_m"]
                top = water.sea_y + math.ceil((level[i:j + 1].max() - water.sea_y) / course - 0.1) * course + rules["quay_high_m"]
                run = _simple(part[i:j + 1], rules["quay_bend_m"])
                out.append((top, np.column_stack([run, [water.level[water.cell(*p)] for p in run]])))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--map", default="")
    ap.add_argument("--only", default="")
    args = ap.parse_args()
    pack = args.map or default_pack()
    home = map3d_dir(pack)
    bake = os.path.join(home, "bake")
    with open(os.path.join(bake, "world.json")) as f:
        world = json.load(f)
    with open(os.path.join(home, "rivers.json")) as f:
        rivers = json.load(f)["rivers"]
    vw, vh = world["vertices"]
    height = np.fromfile(os.path.join(bake, "height_war.r16"), np.float16).reshape(vh, vw).astype(np.float32)
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_bake.csv")) as f:
        rules = {r["key"]: float(r["value"]) for r in csv.DictReader(f) if r["key"].startswith("quay_")}
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv")) as f:
        wall_m = next(float(r["footprint_m"]) for r in csv.DictReader(f) if r["type"] == "wall")
    rows = {}
    with open(os.path.join(bake, "houses.csv")) as f:
        for r in csv.DictReader(f):
            for key in ("x_m", "z_m", "yaw_deg"):
                r[key] = float(r[key])
            r["stretch"] = float(r["stretch"] or 1.0)
            rows.setdefault(r["burg_code"], []).append(r)
    only = set(filter(None, args.only.split(",")))
    origin, m = world["pack_origin"], world["m_per_px"]
    written = []
    with open(os.path.join(ROOT, "data", "maps", pack, "political", "burgs.csv")) as f:
        for b in csv.DictReader(f):
            code = b["burg_code"]
            if code not in rows or (only and code not in only) or b["group"] not in ("town", "city", "capital"):
                continue
            x, z = origin[0] + float(b["x"]) * m, origin[1] + float(b["y"]) * m
            xs, zs = [r["x_m"] for r in rows[code]], [r["z_m"] for r in rows[code]]
            box = (min(xs) - 160, min(zs) - 160, max(xs) + 160, max(zs) + 160)
            water = Water(box, height, origin, world["vertex_m"], world["sea_y"],
                          [r for r in rivers if max(p[3] for p in r["points"]) >= rules["quay_river_m"]], rules["quay_ease_m"])
            for top, line in quays(rows[code], water, rules, wall_m):
                written.append([code, "%.2f" % top, "|".join("%.1f %.1f %.2f" % (p[0] - x, p[1] - z, p[2]) for p in line)])
    with open(os.path.join(bake, "quays.csv"), "w", newline="") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["burg_code", "top_m", "points"])
        w.writerows(written)
    print("bake_quays: %d stages in %d towns" % (len(written), len({r[0] for r in written})))


if __name__ == "__main__":
    main()
