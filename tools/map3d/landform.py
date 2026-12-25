"""The shape of the 3D map's land, on the vertex grid (docs/design/ART_DIRECTION.md):
the low ground laid gentle, a valley round each river, and the gullies running
water cuts into the hills. bake_world.py calls them in that order. No wall-clock
and no unseeded chance: the same heights and numbers give the same land. Every
number is data/screens/map3d/map3d_bake.csv's relief_low_*, valley_* and erosion_*.
"""
import heapq
import math

import numba
import numpy as np
from PIL import Image

VERTEX_M = 20.0
_D8 = ((-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1))


def ease_low_ground(metres, rules):
    """The land's heights with the low ground laid flatter: at and above
    relief_low_to_m they stay the cells', below it they shrink toward
    relief_low_share of themselves at the sea, so plains, valleys and the towns in
    them lie on gentle ground and the mountains keep their height. The curve only
    rises, so nothing that was higher ends lower, and the sea is left as it is."""
    share, top = rules["relief_low_share"], rules["relief_low_to_m"]
    t = np.clip(metres / top, 0.0, 1.0)
    return np.where(metres > 0.0, metres * (share + (1.0 - share) * t * t * (3.0 - 2.0 * t)), metres)


# --- valleys ------------------------------------------------------------------

def valley_spreads(bed, rules):
    """How wide the valley opens at each sample of a course, source -> mouth,
    metres: wide on low ground, narrow in the hills, a notch at the source."""
    up = np.clip(np.asarray(bed, dtype=np.float64) / rules["valley_high_m"], 0.0, 1.0)
    wide = rules["valley_spread_low_m"] + (rules["valley_spread_high_m"] - rules["valley_spread_low_m"]) * up
    t = np.clip(np.arange(len(up)) * VERTEX_M / rules["river_head_m"], 0.0, 1.0)
    return wide * (rules["river_head_share"] + (1.0 - rules["river_head_share"]) * t * t * (3.0 - 2.0 * t))


def valley(height, wet, pts, bed, widths_v, rules, wobble=None):
    """Lay one river's valley into `height` (vertex units, in place). Its floor is
    the bed across the water, a lip of river_depth_m beside it, then
        valley_floor_slope * d + valley_rise_m * (d / spread)^2
    metres over the bed, d metres out from the water: a flat bottom whose sides
    steepen until they meet the hill. Where they meet, the two are blended over at
    most valley_blend_m of height, so no edge shows. Each vertex takes the sample
    of the course whose floor is lowest there, and past valley_reach_m the land is
    its own again. No floor beside the water lies lower than bank_over_sea_m over
    the sea. `wobble` (about 1, the height's shape) stretches the distance, so
    no valley is an even trough. `wet` takes the band beside the water (0..1)."""
    if not len(pts):
        return
    pts = np.asarray(pts, dtype=np.float64)
    reach = rules["valley_reach_m"] / VERTEX_M
    grow = int(math.ceil(reach + float(np.max(widths_v)) * 0.5)) + 1
    H, W = height.shape
    x0, y0 = max(int(pts[:, 0].min()) - grow, 0), max(int(pts[:, 1].min()) - grow, 0)
    x1, y1 = min(int(pts[:, 0].max()) + grow + 1, W), min(int(pts[:, 1].max()) + grow + 1, H)
    if x0 >= x1 or y0 >= y1:
        return
    part = height[y0:y1, x0:x1]
    bend = np.ones(part.shape, np.float32) if wobble is None else wobble[y0:y1, x0:x1].astype(np.float32)
    shape = np.array([rules["river_depth_m"], rules["valley_floor_slope"], rules["valley_rise_m"],
                      rules["valley_blend_m"], rules["river_wet_m"], rules["valley_reach_m"]], dtype=np.float64)
    px, py, bed = pts[:, 0] - x0, pts[:, 1] - y0, np.asarray(bed, dtype=np.float64)
    half, spread = np.asarray(widths_v, dtype=np.float64) * 0.5, valley_spreads(bed, rules)
    far, floor = _valley_floor(part.shape[0], part.shape[1], px, py, bed, half, spread, bend, shape)
    # The course's own steps and bends reach far out as creases: the floor is
    # smoothed, the more the further from the water, whose banks stay exact.
    inside = np.isfinite(floor)
    for r, near_m, full_m in ((2, 40.0, 160.0), (8, 160.0, 700.0)):
        share = np.maximum(mean_round(mean_round(inside.astype(np.float64), r), r), 1e-6)
        soft = mean_round(mean_round(np.where(inside, floor, 0.0), r), r) / share
        t = np.clip((far - near_m) / (full_m - near_m), 0.0, 1.0)
        t = t * t * (3.0 - 2.0 * t)
        floor = np.where(inside, np.where(inside, floor, 0.0) * (1.0 - t) + soft * t, np.inf)
    # its banks stay dry where the bed lies under the sea's level
    floor = np.where(far > 0.0, np.maximum(floor, rules["sea_y_m"] + rules["bank_over_sea_m"]), floor)
    _lay_valley(part, wet[y0:y1, x0:x1], far, floor, shape)


def mean_round(a, r):
    """The mean over a (2r+1)-square round each cell, the edge repeated."""
    for axis in (0, 1):
        p = np.pad(a, [(r + 1, r) if n == axis else (0, 0) for n in range(2)], mode="edge")
        c = np.cumsum(p, axis=axis)
        n = a.shape[axis]
        a = (np.take(c, np.arange(2 * r + 1, 2 * r + 1 + n), axis=axis) - np.take(c, np.arange(n), axis=axis)) / (2 * r + 1)
    return a


@numba.njit(cache=True)
def _floor(d, spread, lip, slope, rise):
    """Metres over the bed, d metres out from the water."""
    return lip * min(d / VERTEX_M, 1.0) + slope * d + rise * (d / spread) ** 2


def graded(courses, rules, height):
    """The beds of `courses` [(pts, bed, widths_v)] cut down to what `height` and all the
    valleys together leave of them, in place. A valley's wide floor undercuts its own course further up, where
    that falls faster than the floor, and any other course beside it that runs higher: such a
    river cuts back into its hill too, or its water would hang in the air. A bed still falls
    wherever it did."""
    if not courses:
        return
    shape = (float(rules["river_depth_m"]), float(rules["valley_floor_slope"]), float(rules["valley_rise_m"]))
    ends = np.cumsum([len(c[0]) for c in courses])[:-1]
    pts = np.concatenate([c[0] for c in courses]).astype(np.float64) * VERTEX_M
    bed = np.concatenate([c[1] for c in courses]).astype(np.float64)
    half = np.concatenate([c[2] for c in courses]).astype(np.float64) * 0.5 * VERTEX_M
    spread = np.concatenate([valley_spreads(c[1], rules) for c in courses])
    falls = np.concatenate([[False], bed[1:] <= bed[:-1]])
    falls[ends] = False
    at = np.clip(np.round(pts / VERTEX_M).astype(np.int64), 0, [height.shape[1] - 1, height.shape[0] - 1])
    bed = np.minimum(bed, height[at[:, 1], at[:, 0]])
    _graded(bed, pts[:, 0], pts[:, 1], half, spread, falls, shape,
            1.0 - float(rules["valley_wobble"]), 0.65 * float(rules["valley_reach_m"]))
    for (_pts, own, _w), new in zip(courses, np.split(bed, ends)):
        own[:] = new


@numba.njit(cache=True)
def _graded(bed, px, py, half, spread, falls, shape, bend, reach):
    lip, slope, rise = shape
    n = len(bed)
    for _ in range(12):
        cut = 0.0
        for i in range(n):
            to = min(bed[i], bed[i - 1]) if falls[i] else bed[i]
            for s in range(n):
                if bed[s] >= to or abs(px[i] - px[s]) > reach + half[s] or abs(py[i] - py[s]) > reach + half[s]:
                    continue
                d = max(math.hypot(px[i] - px[s], py[i] - py[s]) - half[s], 0.0)
                if d <= reach:
                    to = min(to, bed[s] + _floor(d * bend if d > VERTEX_M else d, spread[s], lip, slope, rise))
            cut = max(cut, bed[i] - to)
            bed[i] = to
        if cut < 0.05:
            break


@numba.njit(cache=True)
def _valley_floor(H, W, px, py, bed, half, spread, bend, shape):
    """(metres out from the nearest water, the valley's floor) at each vertex, the floor
    inf where no sample was carried to. The lowest floor may belong to a sample further
    off than the nearest one, so the two are kept apart."""
    lip, slope, rise, _blend, _wet_m, reach = shape
    near = np.full((H, W), -1, np.int32)
    far = np.full((H, W), np.inf)
    by = np.full((H, W), -1, np.int32)
    low = np.full((H, W), np.inf)

    def out(x, y, s):
        return max(math.hypot(x - px[s], y - py[s]) - half[s], 0.0) * VERTEX_M

    for s in range(len(px)):
        x, y = int(round(px[s])), int(round(py[s]))
        if 0 <= x < W and 0 <= y < H:
            d = out(x, y, s)
            v = bed[s] + _floor(d, spread[s], lip, slope, rise)
            if v < low[y, x]:
                low[y, x], near[y, x] = v, s
            if d < far[y, x] or by[y, x] < 0:
                far[y, x], by[y, x] = d, s
    # each vertex learns the best sample from its neighbours, swept from the four corners
    for _ in range(2):
        for sy in (1, -1):
            for sx in (1, -1):
                for yy in range(H):
                    y = yy if sy > 0 else H - 1 - yy
                    for xx in range(W):
                        x = xx if sx > 0 else W - 1 - xx
                        for dy, dx in ((-sy, -sx), (-sy, 0), (-sy, sx), (0, -sx)):
                            ny, nx = y + dy, x + dx
                            if not (0 <= ny < H and 0 <= nx < W):
                                continue
                            s = by[ny, nx]
                            if s >= 0 and s != by[y, x]:
                                d = out(x, y, s)
                                if d < far[y, x]:
                                    far[y, x], by[y, x] = d, s
                            s = near[ny, nx]
                            if s < 0 or s == near[y, x]:
                                continue
                            d = out(x, y, s)
                            if d > 3.0 * reach:
                                continue
                            v = bed[s] + _floor(d, spread[s], lip, slope, rise)
                            if v < low[y, x]:
                                low[y, x], near[y, x] = v, s
    for y in range(H):
        for x in range(W):
            s = near[y, x]
            if s >= 0:
                d = out(x, y, s)
                low[y, x] = bed[s] + _floor(d * bend[y, x] if d > VERTEX_M else d, spread[s], lip, slope, rise)
    return far, low


@numba.njit(cache=True)
def _lay_valley(h, wet, far, floor, shape):
    lip, _slope, _rise, blend, wet_m, reach = shape
    H, W = h.shape
    for y in range(H):
        for x in range(W):
            d = far[y, x]
            if not (d <= reach and floor[y, x] < np.inf):
                continue
            wet[y, x] = max(wet[y, x], min(max(1.0 - d / wet_m, 0.0), 1.0))
            old, new = h[y, x], floor[y, x]
            # the blend grows with the distance, so the lip by the water stays a lip
            k = min(blend, max(d - 2.0 * VERTEX_M, 0.0) * 0.05)
            to = min(old, new)
            if k > 0.0:
                t = max(k - abs(old - new), 0.0) / k
                to -= t * t * k * 0.25
            f = min(max((reach - d) / (0.35 * reach), 0.0), 1.0)
            h[y, x] = old + (to - old) * f * f * (3.0 - 2.0 * f)


# --- running water --------------------------------------------------------------
# On a coarse grid: every cell hands its water to one of its lower neighbours, a
# steeper way the likelier, drawn afresh each round, so no gully keeps to the
# grid's eight directions. Each cell's drained area is summed, the ground cut by an
# implicit Braun-Willett stream-power step (n = 1), slopes over the talus slide,
# and the hillsides creep a little smoother.

def fill_pits(h, outlet):
    """Priority-flood (Barnes 2014): every cell raised to the lowest spill
    height reachable from an `outlet` cell (bool mask), plus a hair per step so
    the filled flats still drain. A copy."""
    out = h.astype(np.float64)
    if outlet.any():
        _flood(out, outlet.copy())
    return out


@numba.njit(cache=True)
def _flood(out, done):
    H, W = out.shape
    heap = [(out[y, x], y, x) for y in range(H) for x in range(W) if done[y, x]]
    heapq.heapify(heap)
    while heap:
        z, y, x = heapq.heappop(heap)
        for dy, dx in _D8:
            ny, nx = y + dy, x + dx
            if 0 <= ny < H and 0 <= nx < W and not done[ny, nx]:
                done[ny, nx] = True
                if out[ny, nx] <= z:
                    out[ny, nx] = z + 1e-3
                heapq.heappush(heap, (out[ny, nx], ny, nx))


@numba.njit(cache=True)
def _chance(i, salt):
    """A fixed 0..1 for a cell and a round (splitmix64)."""
    z = np.uint64(i) * np.uint64(0x9E3779B97F4A7C15) + np.uint64(salt) * np.uint64(0xD1B54A32D192ED03)
    z = (z ^ (z >> np.uint64(30))) * np.uint64(0xBF58476D1CE4E5B9)
    z = (z ^ (z >> np.uint64(27))) * np.uint64(0x94D049BB133111EB)
    z = z ^ (z >> np.uint64(31))
    return float(z >> np.uint64(11)) / 9007199254740992.0


@numba.njit(cache=True)
def receivers(h, dx, salt):
    """The lower neighbour (flat index) each cell hands its water to, drawn by the
    square of the slope toward it; a cell with none keeps it."""
    H, W = h.shape
    rcv = np.arange(H * W)
    share = np.zeros(8)
    for y in range(H):
        for x in range(W):
            total = 0.0
            for n in range(8):
                dy, dx_ = _D8[n]
                ny, nx = y + dy, x + dx_
                share[n] = 0.0
                if 0 <= ny < H and 0 <= nx < W and h[ny, nx] < h[y, x]:
                    drop = (h[y, x] - h[ny, nx]) / (dx * math.hypot(dy, dx_))
                    share[n] = drop * drop
                    total += share[n]
            if total <= 0.0:
                continue
            at = _chance(y * W + x, salt) * total
            for n in range(8):
                if share[n] > 0.0:
                    rcv[y * W + x] = (y + _D8[n][0]) * W + x + _D8[n][1]
                    at -= share[n]
                    if at <= 0.0:
                        break
    return rcv


def drainage_area(h, rcv):
    """Cells drained through each cell (itself included), accumulated from the
    highest down; the order is a STABLE sort of the heights, so ties fall the
    same way on every run. Returns (area, order low -> high)."""
    order = np.argsort(h.ravel(), kind="stable")
    area = np.ones(h.size)
    _drain(area, rcv, order)
    return area, order


@numba.njit(cache=True)
def _drain(area, rcv, order):
    for i in order[::-1]:
        r = rcv[i]
        if r != i:
            area[r] += area[i]


def stream_power(h, rcv, order, area, k, dx, m):
    """One implicit stream-power step (n = 1), worked from the outlets up:
    h_i <- (h_i + F h_rcv) / (1 + F), F = k * area^m / dx. A copy."""
    z = h.ravel().astype(np.float64).copy()
    _cut_down(z, rcv, order, k * area ** m / dx)
    return z.reshape(h.shape)


@numba.njit(cache=True)
def _cut_down(z, rcv, order, f):
    for i in order:
        r = rcv[i]
        if r != i:
            z[i] = (z[i] + f[i] * z[r]) / (1.0 + f[i])


@numba.njit(cache=True)
def slide(z, dx, talus):
    """Every slope steeper than `talus` (rise over run) sheds half its worst excess
    onto the neighbours it stands too steeply over, each by its own excess — once,
    all cells at once. A copy."""
    H, W = z.shape
    out = z.copy()
    for y in range(H):
        for x in range(W):
            total, worst = 0.0, 0.0
            for dy, dx_ in _D8:
                ny, nx = y + dy, x + dx_
                if 0 <= ny < H and 0 <= nx < W:
                    e = z[y, x] - z[ny, nx] - talus * dx * math.hypot(dy, dx_)
                    if e > 0.0:
                        total += e
                        worst = max(worst, e)
            if total <= 0.0:
                continue
            out[y, x] -= 0.5 * worst
            for dy, dx_ in _D8:
                ny, nx = y + dy, x + dx_
                if 0 <= ny < H and 0 <= nx < W:
                    e = z[y, x] - z[ny, nx] - talus * dx * math.hypot(dy, dx_)
                    if e > 0.0:
                        out[ny, nx] += 0.5 * worst * e / total
    return out


@numba.njit(cache=True)
def creep(z, share):
    """Each cell moved `share` of the way to the mean of its eight neighbours, the
    diagonal ones counted half: soil creeping downhill, the same in every direction."""
    H, W = z.shape
    out = z.copy()
    for y in range(1, H - 1):
        for x in range(1, W - 1):
            side = z[y - 1, x] + z[y + 1, x] + z[y, x - 1] + z[y, x + 1]
            corner = z[y - 1, x - 1] + z[y - 1, x + 1] + z[y + 1, x - 1] + z[y + 1, x + 1]
            out[y, x] += share * ((side + 0.5 * corner) / 6.0 - z[y, x])
    return out


def dry_land(height, land, inland, line, rules):
    """The low ground lifted over the water, in place: `inland` ground (past the shore's fringe) stands
    bank_over_sea_m over the sea, and beside a river it rises from the water's edge by river_bank_rise
    a metre until it is river_bank_over_m over the water. Out from the edge into the bed the same
    slope runs on, one vertex far, so that the water's edge is a line and not the vertices' stairs.
    In the shore's fringe (`land` that is not `inland`) only a river's banks are laid so, down to its mouth.
    `line`: the rivers' water by vertex (n x 4: x, y in vertices, the water's height, half its width
    in metres)."""
    vh, vw = height.shape
    off, water = np.full(height.size, np.inf, np.float32), np.zeros(height.size, np.float32)
    reach = 2.0   # vertices past the water's edge
    # half a vertex apart, so that the nearest point is as good as the line
    if len(line):
        mid = 0.5 * (line[1:] + line[:-1])
        line = np.concatenate([line, mid[np.hypot(*np.diff(line[:, :2], axis=0).T) < 1.5]])
    ix, iy = np.rint(line[:, 0]).astype(np.int64), np.rint(line[:, 1]).astype(np.int64)
    wide = line[:, 3] / VERTEX_M + reach
    near = int(math.ceil(wide.max())) if len(line) else 0
    for dy in range(-near, near + 1):
        for dx in range(-near, near + 1):
            x, y = ix + dx, iy + dy
            ok = (math.hypot(dx, dy) <= wide) & (x >= 0) & (x < vw) & (y >= 0) & (y < vh)
            if not ok.any():
                continue
            d = (np.hypot(x - line[:, 0], y - line[:, 1]) * VERTEX_M - line[:, 3])[ok]
            at, own = (y * vw + x)[ok], line[ok, 2]
            won = d < off[at]
            at, d, own = at[won], d[won], own[won]
            order = np.argsort(-d, kind="stable")   # of several at one vertex the nearest is written last
            off[at[order]], water[at[order]] = d[order], own[order]
    off, water = off.reshape(vh, vw), water.reshape(vh, vw)
    by_river = np.isfinite(off)
    bank = water + np.minimum(off * rules["river_bank_rise"], rules["river_bank_over_m"])
    sea = np.where(by_river & (off < VERTEX_M), -np.inf, rules["sea_y_m"] + rules["bank_over_sea_m"])
    bank = np.where(by_river & (off > -VERTEX_M), bank, -np.inf)
    floor = np.where(inland, np.maximum(bank, sea), np.where(land, bank, -np.inf))
    np.copyto(height, floor.astype(height.dtype), where=height < floor)


def erode(height, land, wet, rules, rough=None):
    """The hills carved by running water: the vertex heights averaged onto an
    erosion_cell_m grid, `rough` (metres, the height's shape: small bumps that keep
    the water from running in straight lines) laid over it, pits filled to the sea
    and to the rivers (`wet` 1), then erosion_iters rounds of water, slides and creep.
    Only the CHANGE is brought back to the vertices, softly capped by
    erosion_max_cut_m, faded in from erosion_from_m to erosion_full_m and off toward
    a river's wet band, which keeps its valley. Returns the new heights."""
    if rules.get("erosion_strength", 0.0) <= 0.0:
        return height
    vh, vw = height.shape
    f = max(int(round(rules["erosion_cell_m"] / VERTEX_M)), 1)
    ch, cw = vh // f, vw // f
    dx = f * VERTEX_M

    def coarse(a):
        return a[:ch * f, :cw * f].reshape(ch, f, cw, f)
    z0 = coarse(height).mean(axis=(1, 3)).astype(np.float64)
    if rough is not None:
        z0 += coarse(rough).mean(axis=(1, 3))
    hold = ~(coarse(land).mean(axis=(1, 3)) > 0.5) | (coarse(wet).max(axis=(1, 3)) >= 1.0)
    edge = np.zeros_like(hold)
    edge[0, :] = edge[-1, :] = True
    edge[:, 0] = edge[:, -1] = True
    z0 = fill_pits(z0, hold | edge)
    z = z0.copy()
    for n in range(int(rules["erosion_iters"])):
        rcv = receivers(z, dx, int(rules["erosion_seed"]) + n)
        area, order = drainage_area(z, rcv)
        z = stream_power(z, rcv, order, area, rules["erosion_k"], dx, rules["erosion_m_exp"])
        z = creep(slide(z, dx, rules["erosion_talus"]), rules["erosion_creep"])
        z[hold] = z0[hold]
    z = z0 + creep(creep(z - z0, 0.5), 0.5)   # the last ripples of the coarse grid
    # saturated softly, never clipped flat (a clipped cut leaves a level floor)
    cap = rules["erosion_max_cut_m"]
    delta = z - z0
    delta = np.where(delta < 0, -cap * np.tanh(-delta / cap), cap * 0.3 * np.tanh(delta / (cap * 0.3)))
    full = np.zeros((vh, vw), np.float32)
    full[:ch * f, :cw * f] = np.asarray(Image.fromarray(delta.astype(np.float32)).resize((cw * f, ch * f), Image.BICUBIC))
    lift = np.clip((height - rules["erosion_from_m"])
                   / max(rules["erosion_full_m"] - rules["erosion_from_m"], 1.0), 0, 1)
    return np.where(land, height + rules["erosion_strength"] * lift * (1.0 - wet) * full, height).astype(np.float32)
