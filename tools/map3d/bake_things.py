#!/usr/bin/env python3
"""The things that furnish a place, in the rows of houses.csv: a market's cross, well, stalls and goods,
the goods behind a quay's walk, a town's smithy, a garden behind a merchant's house, a capital's fountain,
the manor house of a village that is a province's seat, the stable in an inn's yard and beside a manor
house, a larger harbour's shipyard, and the ricks, carts
and woodpiles of the farmyards, the villages' byres and the mown fields' edges.

lay() furnishes the whole country after everything else stands: it is given the rows as they are, the
streets and the taken ground (bake_works.Country), and adds to them. A town's things carry the town's
code, ranked after its own rows; a farm's carry the farm's. Each place draws from a stream of its own
(its code and "|things"), so furnishing one moves nothing anywhere else. Everything is pure and in world
metres; a type that map3d_houses.csv does not have is not placed.

The small things follow the ground (map3d_houses.csv's seat `ground`, FOLLOW here): they have no footing,
so one stands only where the ground falls less than ground_max_drop_m across it. The others stand as a
house does. Nothing stands on a road, a street or a quay's walk, in a river, or in the way before the
door of a church, a hall or a palace, and a market's cross, well and fountain keep open ground about
them. Numbers: data/screens/map3d/map3d_bake.csv's thing_*.
"""
import math

import numpy as np

import bake_houses
import bake_works
from bake_houses import VERTEX_M
from bake_quays import WALK_M
from taken_ground import BUILDING, RIVER, ROAD, STREET, axes, drawn_half, half_extents, rects_too_close

WELL, CROSS, FOUNTAIN, SMITHY, GARDEN, MANOR, SHIPYARD = "well", "market_cross", "fountain", "smithy", "garden", "manor_house", "shipyard"
STABLE, INN = "stable", "galleried_inn"
STALLS = ("stall_red", "stall_blue", "stall_gold")
GOODS = ("barrels", "sacks", "crates")
HANDCART = "handcart"
RICK, CART, PILE = "haystack", "hay_cart", "woodpile"
FOLLOW = (WELL, CROSS, HANDCART, RICK, CART, PILE) + STALLS + GOODS   # the rows whose seat is `ground`
YARDS = (SHIPYARD, MANOR)            # what stands alone on open ground: the bake treads a yard round each
MONUMENTS = (FOUNTAIN, CROSS, WELL)   # what a market is built round: each keeps open ground about it
TOWNS = ("town", "city", "capital")
HALLS = ("town_hall", "market_hall")   # the houses whose doors keep their way, as a landmark's does
MERCHANT = "merchant_"                 # what a large house's type begins with
MARKET = 3                             # streets.csv's rank of a market's four corners
STEP_M = 2.0                           # a market is searched this finely


def _turn(ahead, across, yaw):
    """(ahead, across) of a yaw as an offset."""
    (ax, az), (bx, bz) = axes(yaw)
    return ahead * ax + across * bx, ahead * az + across * bz


def market(streets, place):
    """A settlement's market from its rows of streets.csv: (x, z, half its depth, half its length, the yaw
    from the church over it to the street), or None where it has none."""
    for s in streets:
        if int(s["rank"]) == MARKET:
            c = np.array([[float(v) for v in p.split()] for p in s["points"].split("|")]) + place
            ahead, across = 0.5 * (c[0] - c[3]), 0.5 * (c[0] - c[1])
            x, z = c.mean(axis=0).tolist()
            return x, z, float(np.hypot(*ahead)), float(np.hypot(*across)), math.degrees(math.atan2(ahead[0], ahead[1]))
    return None


def ways(rows, rules, types):
    """The way kept free before the door of each church, palace and hall among `rows`: [(x, z, half, yaw)]."""
    out = []
    deep, wide = 0.5 * rules["thing_door_way_m"], 0.5 * rules["thing_door_wide_m"]
    for r in rows:
        if types[r["type"]]["role"] == "landmark" or r["type"] in HALLS:
            hd, hw = drawn_half(r, types)
            ox, oz = _turn(hd + deep, 0.0, r["yaw_deg"])
            out.append((r["x_m"] + ox, r["z_m"] + oz, (deep, min(hw, wide)), r["yaw_deg"]))
    return out


class Site:
    """One settlement or farm as it is furnished: `rows` are its own, `out` what it is given."""

    def __init__(self, code, rows, rules, types, country):
        self.code, self.rows, self.rules, self.types, self.country = code, rows, rules, types, country
        self.out = []
        self.rng = np.random.default_rng(bake_houses._seed(code + "|things"))
        self.__ways = ways(rows, rules, types)
        self.__open = []   # the monuments it has been given: [(x, z, half, yaw)]

    def half(self, kind):
        return half_extents(self.types[kind])

    def free(self, kind, x, z, yaw, gap=None):
        """Whether a thing may stand here: clear of all that is taken (`gap` from a building, thing_clear_m
        where none is given), out of every door's way, dry, and on ground that falls no more than its seat bears."""
        r, c, half = self.rules, self.country, self.half(kind)
        way = r["thing_way_clear_m"]
        gaps = {BUILDING: r["thing_clear_m"] if gap is None else gap, ROAD: way, STREET: way, RIVER: r["house_river_clear_m"]}
        if not c.ground.clear(x, z, half, yaw, gaps):
            return False
        if any(rects_too_close(x, z, half, yaw, wx, wz, wh, wy, 0.0) for wx, wz, wh, wy in self.__ways):
            return False
        if any(rects_too_close(x, z, half, yaw, mx, mz, mh, my, r["thing_monument_clear_m"]) for mx, mz, mh, my in self.__open):
            return False
        if kind in FOLLOW:
            return c.dry(x, z, half, yaw, 0.0) and c.drop(x, z, half, yaw) < r["ground_max_drop_m"]
        return c.dry(x, z, half, yaw, r["house_shore_min_m"]) and c.drop(x, z, half, yaw) <= r["house_max_drop_m"]

    def put(self, kind, x, z, yaw, gap=None, check=True):
        """Stand a thing here if it may: its row added and its ground taken."""
        if kind not in self.types or (check and not self.free(kind, x, z, yaw, gap)):
            return False
        self.country.ground.add_rect(BUILDING, x, z, self.half(kind), yaw)
        if kind in MONUMENTS:
            self.__open.append((x, z, self.half(kind), yaw))
        self.out.append(bake_works._row(self.code, len(self.rows) + len(self.out), x, z, yaw, kind))
        return True

    def first(self, kind, spots, gap=None):
        """The thing at the first of `spots` ([(x, z, yaw)]) where it may stand."""
        return kind in self.types and any(self.put(kind, x, z, yaw, gap) for x, z, yaw in spots)

    def together(self, kinds, x, z, yaw, gap):
        """`kinds` side by side from (x, z) across `yaw`, `gap` apart, all of them or none."""
        kinds = [k for k in kinds if k in self.types]
        spots, off = [], 0.0
        for k in kinds:
            wide = self.half(k)[1]
            ox, oz = _turn(0.0, off + wide, yaw)
            spots.append((k, x + ox, z + oz))
            off += 2.0 * wide + gap
        if not kinds or not all(self.free(k, px, pz, yaw, gap) for k, px, pz in spots):
            return False
        for k, px, pz in spots:
            self.put(k, px, pz, yaw, check=False)
        return True


# ---- a market ----

def _on(m, inset):
    """The spots on a market `inset` from its edges, in its own frame: [(ahead, across)], the middle first."""
    _x, _z, hd, hw, _face = m
    out = [(float(a), float(c)) for a in np.arange(-hd + inset, hd - inset + 1e-6, STEP_M)
           for c in np.arange(-hw + inset, hw - inset + 1e-6, STEP_M)]
    return sorted(out, key=lambda p: (math.hypot(*p), p))


def _spots(m, offsets, yaw=None):
    x, z, _hd, _hw, face = m
    return [(x + ox, z + oz, face if yaw is None else yaw) for ox, oz in (_turn(a, c, face) for a, c in offsets)]


def _stall_row(site, m, row, side):
    """A row of stalls along one side of a market, their fronts to its middle and every post on the whole
    paving (thing_stall_edge_m in from the market's edges): along the long side `side` first, then the
    other, then a head. False where no side has the room."""
    r = site.rules
    x, z, hd, hw, face = m
    edge, gap = r["thing_stall_edge_m"], r["thing_stall_gap_m"]
    deep = site.half(row[0])[0]
    long = sum(2.0 * site.half(k)[1] for k in row) + gap * (len(row) - 1)
    for head, s in ((False, side), (False, -side), (True, side), (True, -side)):
        depth, length = (hw, hd) if head else (hd, hw)
        out = s * (depth - deep - edge)
        yaw = face + (-90.0 * s if head else (180.0 if s > 0 else 0.0))
        for t0 in np.arange(-length + edge, length - edge - long + 1e-6, 1.0):
            # together() runs across its own yaw: from the row's far end where that runs back
            if head:
                start = _turn(float(t0) if s > 0 else float(t0) + long, out, face)
            else:
                start = _turn(out, float(t0) if s < 0 else float(t0) + long, face)
            if site.together(row, x + start[0], z + start[1], yaw, gap):
                return True
    return False


def furnish_market(site, group, m):
    """A market's own: a capital's fountain and a town's cross about its middle, the well toward one head,
    a town's row of stalls along one side with their fronts to the middle, its goods at the rim. A
    village's market has the well alone."""
    r = site.rules
    _x, _z, hd, hw, face = m
    town = group in TOWNS
    if group == "capital" and FOUNTAIN in site.types:
        site.first(FOUNTAIN, _spots(m, _on(m, max(site.half(FOUNTAIN)) + 1.0)))
    if town and CROSS in site.types:
        site.first(CROSS, _spots(m, _on(m, max(site.half(CROSS)) + 1.0)))
    if WELL in site.types:
        head = 1.0 if site.rng.random() < 0.5 else -1.0
        off = r["thing_well_off"] * hw
        site.first(WELL, _spots(m, sorted(_on(m, max(site.half(WELL)) + 1.0),
                                          key=lambda p: (math.hypot(p[0], p[1] - head * off), p))))
    if not town:
        return
    kinds = [k for k in STALLS if k in site.types]
    side = 1.0 if site.rng.random() < 0.5 else -1.0
    order = [kinds[i] for i in site.rng.permutation(len(kinds))] if kinds else []
    want = int(r["thing_stalls_%s" % group])
    # a row that does not fit whole on the paving is a shorter row, down to two stalls, and the stalls
    # it leaves out make a second row where there is room for one
    stood = 0
    for _row in range(2 if order else 0):
        for n in range(want - stood, 1, -1):
            if _stall_row(site, m, [order[(stood + i) % len(order)] for i in range(n)], side):
                stood += n
                break
        else:
            break
    goods = [k for k in GOODS if k in site.types]
    goods = [goods[i] for i in site.rng.permutation(len(goods))][:int(r["thing_goods"])]
    if site.rng.random() < r["thing_handcart_share"]:
        goods.append(HANDCART)
    # the heap runs across from its first: all of it on the market, the nearest the rim first
    long = sum(2.0 * site.half(k)[1] for k in goods) + r["thing_goods_gap_m"] * max(len(goods) - 1, 0)
    edge = r["thing_market_edge_m"] + max([site.half(k)[0] for k in goods], default=0.0)
    rim = sorted([p for p in _on(m, edge) if p[1] + long <= hw - r["thing_market_edge_m"]],
                 key=lambda p: (-max(abs(p[0]) / max(hd, 1.0), abs(p[1] + 0.5 * long) / max(hw, 1.0)), p))
    for px, pz, yaw in _spots(m, rim):
        if site.together(goods, px, pz, yaw, r["thing_goods_gap_m"]):
            break


# ---- a town's own ----

def furnish_quay(site):
    """Goods behind the quay's walk by each of a port's cranes, their fronts to the water."""
    r = site.rules
    for crane in [q for q in site.rows if q["type"] == bake_works.CRANE]:
        goods = [k for k in GOODS if k in site.types]
        goods = [goods[i] for i in site.rng.permutation(len(goods))][:int(r["thing_goods"])]
        if not goods:
            return
        back = WALK_M + max(site.half(k)[0] for k in goods) + r["thing_way_clear_m"] + 0.5
        for across in r["thing_quay_side_m"] * np.array([1.0, -1.0, 2.0, -2.0, 0.0, 3.0, -3.0]):
            ox, oz = _turn(-back, float(across), crane["yaw_deg"])
            if site.together(goods, crane["x_m"] + ox, crane["z_m"] + oz, crane["yaw_deg"], r["thing_goods_gap_m"]):
                break


def smithy(site, streets, place, m, reach):
    """A town's smithy beside the end of a street, its front to it: outside the market's quarter and off
    the merchants' houses, a side street's end before a lane's before a main street's, the farthest first."""
    if SMITHY not in site.types:
        return
    r = site.rules
    hd, hw = site.half(SMITHY)
    mid = m[:2] if m else place
    merchants = [(q["x_m"], q["z_m"]) for q in site.rows if q["type"].startswith(MERCHANT)]
    ends = []
    for s in streets:
        rank = int(s["rank"])
        if rank >= MARKET:
            continue
        p = np.array([[float(v) for v in q.split()] for q in s["points"].split("|")]) + place
        for end, before in ((p[-1], p[-2]), (p[0], p[1])) if len(p) > 1 else ():
            d = end - before
            long = float(np.hypot(*d))
            away = math.hypot(end[0] - mid[0], end[1] - mid[1])
            if long > 1e-6 and away >= r["street_market_reach"] * reach:
                ends.append(((1, 2, 0).index(rank), -away, float(end[0]), float(end[1]), d / long, float(s["half_m"])))
    for _rank, _away, ex, ez, way, wide in sorted(ends, key=lambda e: e[:4]):
        bearing = math.degrees(math.atan2(way[0], way[1]))
        for side in (90.0, -90.0):
            ox, oz = _turn(wide + hd + r["thing_clear_m"], 0.0, bearing + side)
            x, z = ex + ox - way[0] * hw, ez + oz - way[1] * hw
            if all(math.hypot(x - mx, z - mz) >= r["thing_smithy_merchant_m"] for mx, mz in merchants) \
                    and site.put(SMITHY, x, z, bearing + side + 180.0):
                return


def gardens(site):
    """A walled garden behind some of the merchants' houses that have the room, its gate to the house."""
    if GARDEN not in site.types:
        return
    r = site.rules
    deep = site.half(GARDEN)[0]
    for q in [q for q in site.rows if q["type"].startswith(MERCHANT)]:
        ox, oz = _turn(-(drawn_half(q, site.types)[0] + deep + r["thing_clear_m"]), 0.0, q["yaw_deg"])
        x, z = q["x_m"] + ox, q["z_m"] + oz
        if site.free(GARDEN, x, z, q["yaw_deg"], r["house_gap_m"]) and site.rng.random() < r["thing_garden_share"]:
            site.put(GARDEN, x, z, q["yaw_deg"], check=False)


def manor_house(site, place, reach):
    """The manor house of a village that is a province's seat: on the nearest free ground at its edge,
    its front to the village."""
    r = site.rules
    for far in np.arange(r["thing_manor_from_m"], reach * 1.2, 10.0) if MANOR in site.types else ():
        for a in range(0, 360, 15):
            ox, oz = _turn(float(far), 0.0, float(a))
            if site.put(MANOR, place[0] + ox, place[1] + oz, a + 180.0, r["thing_manor_clear_m"]):
                return


def inn_stables(site):
    """A stable across the yard behind each galleried inn that has the room, its doors to the inn."""
    if STABLE not in site.types:
        return
    r = site.rules
    deep = site.half(STABLE)[0]
    for q in [q for q in site.rows if q["type"] == INN]:
        ox, oz = _turn(-(drawn_half(q, site.types)[0] + r["thing_stable_yard_m"] + deep), 0.0, q["yaw_deg"])
        site.put(STABLE, q["x_m"] + ox, q["z_m"] + oz, q["yaw_deg"], r["house_gap_m"])


def manor_stable(site):
    """A stable at the side of the yard round the manor house the site was given, its doors to the house:
    across the yard from one of the house's ends, the first that is free."""
    manors = [q for q in site.out if q["type"] == MANOR]
    if STABLE not in site.types or not manors:
        return
    r, q = site.rules, manors[0]
    off = drawn_half(q, site.types)[1] + r["thing_stable_yard_m"] + site.half(STABLE)[0]
    for side in (1.0, -1.0):
        ox, oz = _turn(0.0, side * off, q["yaw_deg"])
        if site.put(STABLE, q["x_m"] + ox, q["z_m"] + oz, q["yaw_deg"] - side * 90.0, r["house_gap_m"]):
            return


def shipyard(site):
    """A larger harbour's shipyard on the shore by the town, outside its quay (whose walk is taken): the
    slip's end in the sea with water beyond it, the yard on dry ground. The model's +x looks to the water."""
    if SHIPYARD not in site.types or not site.rows:
        return
    r, c = site.rules, site.country
    sea = r["sea_y_m"]
    hd, hw = site.half(SHIPYARD)
    slip = r["thing_shipyard_slip_m"]         # the length of the slip, the water's end of the box
    at = np.array([(q["x_m"], q["z_m"]) for q in site.rows])
    reach = r["thing_shipyard_reach_m"]
    (x0, z0), (x1, z1) = (c.at(*p) for p in (at.min(axis=0) - reach, at.max(axis=0) + reach))
    x0, z0, x1, z1 = max(int(x0), 2), max(int(z0), 2), min(int(x1) + 1, c.vw - 3), min(int(z1) + 1, c.vh - 3)
    if x1 - x0 < 2 or z1 - z0 < 2:
        return
    part = c.height[z0:z1 + 1, x0:x1 + 1]
    land, wet = part > sea, part <= sea - r["thing_shipyard_deep_m"]
    shore = land[1:-1, 1:-1] & (wet[:-2, 1:-1] | wet[2:, 1:-1] | wet[1:-1, :-2] | wet[1:-1, 2:])
    found = []
    for i, j in zip(*(v + 1 for v in np.nonzero(shore))):
        gx, gz = float(part[i, j + 1] - part[i, j - 1]), float(part[i + 1, j] - part[i - 1, j])
        if math.hypot(gx, gz) < 1e-6:
            continue
        sx, sz = (j + x0) * VERTEX_M + c.origin[0], (i + z0) * VERTEX_M + c.origin[1]
        d = float(np.hypot(at[:, 0] - sx, at[:, 1] - sz).min())
        if d <= reach:
            found.append((d, sx, sz, math.degrees(math.atan2(-gx, -gz))))
    for _d, sx, sz, down in sorted(found):
        for swing in (0.0, 20.0, -20.0):
            yaw = down + swing - 90.0
            _, (wx, wz) = axes(yaw)
            edge = next((s for s in np.arange(0.0, 1.3 * VERTEX_M, 1.0) if c.height_at(sx + wx * s, sz + wz * s) <= sea), None)
            for back in (0.8 * slip, slip, 1.25 * slip, 1.5 * slip) if edge is not None else ():
                # the slip's head `back` behind the water's edge, the box's middle half its width behind the slip's end
                x, z = sx + wx * (edge - back + slip - hw), sz + wz * (edge - back + slip - hw)
                if c.height_at(x + wx * (hw - 1.0), z + wz * (hw - 1.0)) > sea - 0.5 * r["thing_shipyard_deep_m"] \
                        or c.height_at(x + wx * (hw + r["thing_shipyard_water_m"]), z + wz * (hw + r["thing_shipyard_water_m"])) > sea - r["thing_shipyard_deep_m"]:
                    continue
                yard = (x - wx * 0.5 * slip, z - wz * 0.5 * slip)
                half = (hd, hw - 0.5 * slip)
                if not c.dry(yard[0], yard[1], half, yaw, 0.0) or c.drop(yard[0], yard[1], half, yaw) > r["house_max_drop_m"]:
                    continue
                gap = r["thing_shipyard_clear_m"]
                if c.ground.clear(x, z, (hd, hw), yaw, {BUILDING: gap, ROAD: gap, STREET: gap, RIVER: r["thing_shipyard_river_m"]}):
                    site.put(SHIPYARD, x, z, yaw, check=False)
                    return


# ---- the farmyards ----

def _beside(site, q, kind):
    """Where a farmyard's thing may stand by a building `q`, the likeliest first: [(x, z, yaw, its gap from a wall)].
    A woodpile leans on a gable, a rick stands off either end, a cart before the front."""
    r = site.rules
    hd, hw = drawn_half(q, site.types)
    kd, kw = site.half(kind)
    out = []
    if kind == PILE:
        lean = r["thing_lean_m"]
        out = [(0.0, s * (hw + kd + lean), 90.0 * s, lean) for s in (1.0, -1.0)]
        out += [(-(hd + kd + lean), s * 0.4 * hw, 180.0, lean) for s in (1.0, -1.0)]
    elif kind == RICK:
        for off in r["thing_rick_off_m"] * np.array([1.0, 2.0, 3.0]):
            out += [(a, s * (hw + kw + float(off)), 0.0, None) for s in (1.0, -1.0) for a in (0.0, hd, -hd)]
    else:
        for off in r["thing_cart_off_m"] * np.array([1.0, 2.0]):
            out += [(hd + kw + float(off), c * hw, 90.0, None) for c in (0.0, 0.6, -0.6)]
            out += [(a, s * (hw + kw + float(off)), 0.0, None) for s in (1.0, -1.0) for a in (hd, -hd)]
    return [(q["x_m"] + ox, q["z_m"] + oz, q["yaw_deg"] + turn, gap)
            for (ox, oz), turn, gap in ((_turn(a, c, q["yaw_deg"]), t, g) for a, c, t, g in out)]


def _stand(site, kind, by):
    """`kind` at the first place by one of the buildings `by` where it may stand."""
    if kind not in site.types:
        return False
    return any(site.put(kind, x, z, yaw, gap) for q in by for x, z, yaw, gap in _beside(site, q, kind))


def furnish_farm(site):
    """A farmstead's yard: one to thing_farm_max of a rick, a cart and a woodpile, each a kind of its own.
    The pile is the house's, the rick and the cart the barn's or the byre's."""
    homes = [q for q in site.rows if site.types[q["type"]]["role"] == "house"]
    barns = [q for q in site.rows if site.types[q["type"]]["role"] == "barn" and site.types[q["type"]].get("in", {}).get("farm", 0.0) > 0.0]
    want = int(site.rng.integers(1, int(site.rules["thing_farm_max"]) + 1))
    for i in site.rng.permutation(3):
        if len(site.out) < want:
            kind = (RICK, CART, PILE)[i]
            _stand(site, kind, homes if kind == PILE else barns or homes)


def furnish_byres(site):
    """A village's byres: beside thing_byre_share of them a rick, a cart or a woodpile."""
    for q in [q for q in site.rows if q["type"] == "byre"]:
        if site.rng.random() < site.rules["thing_byre_share"]:
            _stand(site, (RICK, CART, PILE)[int(site.rng.integers(0, 3))], [q])


def meadow_edges(meadow, rules, types, country):
    """The spots on the edges of the mown fields where a rick may stand, n x 2: `meadow` is true at the
    vertices of a meadow. Off the buildings and the ways, on ground level enough."""
    if meadow is None or RICK not in types or not meadow.any():
        return np.zeros((0, 2))
    inner = meadow.copy()
    inner[1:] &= meadow[:-1]
    inner[:-1] &= meadow[1:]
    inner[:, 1:] &= meadow[:, :-1]
    inner[:, :-1] &= meadow[:, 1:]
    vz, vx = np.nonzero(meadow & ~inner)
    pts = np.stack([vx * VERTEX_M + country.origin[0], vz * VERTEX_M + country.origin[1]], axis=1).astype(np.float64)
    ok = np.ones(len(pts), bool)
    gap = rules["thing_rick_field_clear_m"]
    for kind in (BUILDING, ROAD, STREET, RIVER):
        ok[ok] = country.ground.distances(kind, pts[ok], gap) >= gap
    return pts[ok]


def meadow_rick(site, spots, taken):
    """One rick on the nearest mown field's edge within thing_rick_reach_m of the place, thing_rick_apart_m
    from every other (`taken`, [(x, z)], added to)."""
    r = site.rules
    if not len(spots) or not site.rows:
        return
    mid = np.array([(q["x_m"], q["z_m"]) for q in site.rows]).mean(axis=0)
    d = np.hypot(spots[:, 0] - mid[0], spots[:, 1] - mid[1])
    for i in np.argsort(d, kind="stable"):
        if d[i] > r["thing_rick_reach_m"]:
            return
        x, z = spots[i].tolist()
        if all(math.hypot(x - tx, z - tz) >= r["thing_rick_apart_m"] for tx, tz in taken) \
                and site.put(RICK, x, z, float(site.rng.uniform(0.0, 360.0))):
            taken.append((x, z))
            return


# ---- the country ----

def lay(burgs, settled, farms, streets, seats, meadow, rules, types, country):
    """Everything this file places: rows of houses.csv, taken in the country's ground as they are laid.
    `burgs`: [(burgs.csv's row, x, z)]; `settled` and `farms`: {code: its rows}; `streets`: streets.csv's
    rows; `seats`: the codes of the settlements that are a province's seat; `meadow`: true at the
    vertices of a mown field, or None."""
    own = bake_works.by_code(streets)
    rows, sites = [], []
    for b, x, z in burgs:
        code, group = b["burg_code"], b["group"]
        if not settled.get(code):
            continue
        site = Site(code, settled[code], rules, types, country)
        ways_of = own.get(code, [])
        m = market(ways_of, (x, z))
        reach = _reach(site.rows, (x, z))
        if m:
            furnish_market(site, group, m)
        if group in TOWNS:
            furnish_quay(site)
            smithy(site, ways_of, (x, z), m, reach)
            gardens(site)
            inn_stables(site)
            if int(b.get("is_port") or 0) and (group != "town" or bake_works.crane_count(b, rules) > 1):
                shipyard(site)
        else:
            furnish_byres(site)
            if code in seats:
                manor_house(site, (x, z), reach)
                manor_stable(site)
        sites.append((site, group not in TOWNS))
    for code, farm in farms.items():
        site = Site(code, farm, rules, types, country)
        furnish_farm(site)
        sites.append((site, True))
    spots, taken = meadow_edges(meadow, rules, types, country), []
    for site, rural in sites:
        if rural:
            meadow_rick(site, spots, taken)
        rows += site.out
    return rows


def _reach(rows, place):
    """How far from its point a settlement's buildings stand."""
    return max(math.hypot(q["x_m"] - place[0], q["z_m"] - place[1]) for q in rows)


def tally(rows):
    """The things among `rows` in words, for the bake's print."""
    kinds = [r["type"] for r in rows]
    names = (CROSS, WELL, FOUNTAIN, SMITHY, GARDEN, MANOR, STABLE, SHIPYARD, RICK, CART, PILE, HANDCART)
    return ", ".join(["%s %d" % (k.replace("_", " "), kinds.count(k)) for k in names]
                     + ["stalls %d" % sum(kinds.count(k) for k in STALLS), "heaps of goods %d" % sum(kinds.count(k) for k in GOODS)])
