"""A settlement laid out by its streets (docs/design/ART_DIRECTION.md, "Places are
systems"): the drawn roads that pass are its main streets, they meet in a market,
side streets and back lanes make the blocks, and the houses stand along them wall to
wall, their yards and sheds behind. Everything is in metres from the burg's point, +x
east, +z south.

A yaw turns a building's front to (sin yaw, cos yaw). Every number is
data/screens/map3d/map3d_bake.csv's street_*.
"""
import csv
import math

import numpy as np

import bake_castles
import bake_houses
import landform
import taken_ground
from taken_ground import BUILDING, RIVER, ROAD, SQUARE

VERTEX_M = bake_houses.VERTEX_M


def load_places(path):
    """data/screens/map3d/map3d_places.csv: {place: {kind of building: how much likelier}}."""
    with open(path) as f:
        return {r["place"]: {k: float(r[k]) for k in ("daub", "plain", "stone", "slate", "barns")} for r in csv.DictReader(f)}


def place_of(burg, height_m, lives_on, rules):
    """What kind of place a settlement is: a key of map3d_places.csv. `lives_on` is
    {a manor's chief good: how many of the manors round it}."""
    most = max(sorted(lives_on), key=lambda k: lives_on[k]) if lives_on else ""
    if height_m >= rules["street_highland_m"] or (most in ("stone", "iron", "sheep") and height_m >= 0.4 * rules["street_highland_m"]):
        return "highland"
    if int(burg.get("is_port", 0) or 0) or most == "fish":
        return "coast"
    return "forest" if most == "wood" else "plain"


def types_of(types, place):
    """The type table as a place builds: each house's shares by its walls and
    roof, and where stone is the rule a stone house one rank of settlement lower."""
    out = {}
    for k, r in types.items():
        r = dict(r)
        if r["role"] == "house":
            wall = {"house_wall_daub": "daub", "house_wall_stone": "stone"}.get(r["wall"], "plain")
            much = place[wall] * (place["slate"] if r["roof"] == "house_roof_slate" else 1.0)
            r["in"] = {q: w * much for q, w in r.get("in", {}).items()}
            if wall == "stone" and place["stone"] > 1.0:
                order = bake_houses.GROUP_ORDER
                r["min_group"] = order[max(order.index(r["min_group"]) - 1, 0)]
        out[k] = r
    return out


class Street:
    """`points` along its middle, `half` its half width; `rank` 0 for a main street,
    1 a side street, 2 a back lane. `built` False: no house fronts it. `joins`: the street it
    leads to, and where on both (the ends of the two stretches that touch)."""

    def __init__(self, points, half, rank, built=True):
        self.points, self.half, self.rank, self.built = [tuple(map(float, p)) for p in points], half, rank, built
        self.joins = None

    def walk(self, step):
        """(x, z, bearing as a yaw, metres along) every `step` metres."""
        gone = 0.0
        left = 0.0
        for (x0, z0), (x1, z1) in zip(self.points, self.points[1:]):
            length = math.hypot(x1 - x0, z1 - z0)
            if length < 1e-6:
                continue
            yaw = math.degrees(math.atan2(x1 - x0, z1 - z0))
            t = left
            while t < length:
                yield x0 + (x1 - x0) * t / length, z0 + (z1 - z0) * t / length, yaw, gone + t
                t += step
            left = t - length
            gone += length


MINSTER = "minster"


def minsters(burgs, realm):
    """The codes of the settlements that have the minster, a tier above every church and so the rarest
    building of the map: the capital of `realm`, the player's own, and the greatest city that is no capital."""
    seats = [b for b in burgs if b["kingdom_code"] == realm and b["group"] == "capital"]
    cities = sorted((b for b in burgs if b["group"] == "city"), key=lambda b: (-float(b["population"] or 0), b["burg_code"]))
    return {b["burg_code"] for b in seats[:1] + cities[:1]}


def _turn(x, z, yaw):
    """(ahead, across) of a yaw to an offset."""
    (ax, az), (bx, bz) = taken_ground.axes(yaw)
    return x * ax + z * bx, x * az + z * bz


class Plan:
    """One settlement as it is laid out: its streets, its market and its rows."""

    def __init__(self, burg, rules, types, land, height, k, vw, vh, ground):
        self.burg, self.rules, self.types = burg, rules, types
        place = burg.get("place") or {}   # its row of map3d_places.csv
        self.build = types_of(types, place) if place else types
        self.barns = place.get("barns", 1.0)
        self.code, self.group = str(burg["burg_code"]), str(burg.get("group", "village"))
        self.features = set(str(burg.get("features") or "").split("|"))
        self.ground = ground
        self.rng = np.random.default_rng(bake_houses._seed(self.code + "|streets"))
        self.streets, self.rows, self.wall, self.market = [], [], [], None
        self.__land, self.__height, self.__vw, self.__vh, self.__k = land, height, vw, vh, k
        self.__cx, self.__cy = float(burg["x"]) * k, float(burg["y"]) * k
        self.__shore = rules["house_port_shore_min_m" if int(burg.get("is_port", 0) or 0) else "house_shore_min_m"]
        people = float(burg.get("population") or 0)
        lo, hi, few, many = (rules["street_%s_%s" % (key, self.group if self.group in ("town", "city", "capital") else "village")]
                             for key in ("houses_min", "houses_max", "people_min", "people_max"))
        self.target = int(round(lo + (hi - lo) * float(np.clip((people - few) / max(many - few, 1.0), 0.0, 1.0)) ** 0.7))
        # as far as the target would reach along a town's streets, or a village's one
        self.rural = self.group in ("village", "fort")
        self.reach = 60.0 + (self.target * 6.5 if self.rural else 15.5 * math.sqrt(self.target))
        self.castle, self.mid = None, (0.0, 0.0)
        self.__whole = []   # the streets that stay whole whether houses stand on them or not

    # -- the ground ------------------------------------------------------------

    def buildable(self, x, z, half, yaw, gaps, drop=None):
        """Whether a rectangle stands dry, level enough and clear of what is taken."""
        vx, vy = self.__cx + x / VERTEX_M, self.__cy + z / VERTEX_M
        if not bake_houses._footprint_dry(self.__land, vx, vy, half, yaw, self.__vw, self.__vh, self.__shore):
            return False
        if bake_houses._footprint_drop(self.__height, vx, vy, half, yaw, self.__vw, self.__vh) \
                > (drop or self.rules["house_max_drop_m"]):
            return False
        return self.ground.clear(x, z, half, yaw, gaps) and self.__over_sea(x, z, half, yaw)

    def __over_sea(self, x, z, half=(0.0, 0.0), yaw=0.0):
        """Whether a rectangle's middle and corners lie over the sea's level, as a river's water does."""
        low = self.rules["sea_y_m"] + self.rules["river_over_sea_m"]
        return all(self.height_at(x + dx, z + dz) > low for dx, dz in
                   (_turn(a * half[0], b * half[1], yaw) for a, b in ((0, 0), (1, 1), (1, -1), (-1, 1), (-1, -1))))

    def height_at(self, x, z):
        """The ground's height, metres, at a spot."""
        return bake_houses._height_at(self.__height, self.__cx + x / VERTEX_M, self.__cy + z / VERTEX_M, self.__vw, self.__vh)

    def passable(self, x, z):
        """Whether a street can lie at a spot: dry, and not in a river."""
        vx, vy = self.__cx + x / VERTEX_M, self.__cy + z / VERTEX_M
        return bake_houses._dry(self.__land, vx, vy, self.__vw, self.__vh, 6.0) \
            and bake_houses._slope(self.__height, vx, vy, self.__vw, self.__vh) < self.rules["house_max_slope"] \
            and self.ground.clear(x, z, (3.0, 3.0), 0.0, {RIVER: 4.0, SQUARE: 0.0, BUILDING: 3.0}) \
            and self.__over_sea(x, z)

    # -- streets ---------------------------------------------------------------

    def lay_main(self):
        """The arms the drawn roads give, or one street along the slope where none passes.
        In a town where the road ends its street runs on, so the blocks lie on both sides; a
        village whose road has no room for houses (in a gorge, along the shore) stands beside
        it on a street of its own."""
        r = self.rules
        arms, ways = self.__arms(), []
        if self.rural and self.__room(arms) < 0.5 * r["street_houses_min_village"] and self.__apart(arms):
            return
        self.streets += arms
        if not arms:
            self.mid = self.__free_spot()
            yaw = self.__level_way()
            ways = [yaw, yaw + 180.0]
        elif not self.rural:
            out = [_out(a) for a in arms]
            if not any(abs(_way(a, b)) > 100.0 for a in out for b in out):
                ways = [out[0] + 180.0]
        for way in ways:
            arm = self.__draw(self.mid, way, self.reach, r["street_side_half_m" if self.rural else "street_main_half_m"], 0)
            if arm is not None:
                self.streets.append(arm)
                self.ground.add_line(ROAD, arm.points, arm.half)

    def __room(self, streets):
        """About how many of a village's houses find room along `streets`."""
        house, step, spots = (5.0, 5.0), 9.0, 0   # half a small house; a plot is two steps wide
        for s in streets:
            for x, z, yaw, _gone in s.walk(step):
                if math.dist((x, z), self.mid) > self.reach:
                    continue
                for side in (90.0, -90.0):
                    face = yaw - side
                    dx, dz = _turn(-(s.half + house[0] + self.rules["street_front_m"]), 0.0, face)
                    spots += self.buildable(x + dx, z + dz, house, face, {ROAD: 0.3, RIVER: self.rules["house_river_clear_m"],
                                                                          BUILDING: self.rules["street_gap_village_m"]})
        return 0.5 * spots

    def __apart(self, roads):
        """The village on a street of its own, where in reach the most houses find room and
        nearest its point, with a lane to `roads`. False, and nothing laid, where none has more
        room than the roads give."""
        was, best = self.mid, None
        for away in np.arange(0.0, 1.5 * self.reach, 24.0):
            if best and best[0] >= self.target - away / 24.0:
                break   # none further off is worth more
            n = max(int(2.0 * math.pi * away / 24.0), 1)
            for i in range(n):
                self.mid = _turn(away, 0.0, 360.0 * i / n)
                if not self.passable(*self.mid):
                    continue
                yaw = self.__level_way()
                arms = [a for a in (self.__draw(self.mid, w, self.reach, self.rules["street_side_half_m"], 0) for w in (yaw, yaw + 180.0)) if a]
                worth = min(self.__room(arms), self.target) - away / 24.0
                if arms and (best is None or worth > best[0]):
                    best = (worth, self.mid, arms)
        self.mid = was
        if best is None or self.__room(best[2]) <= self.__room(roads):
            return False
        _worth, self.mid, self.streets = best
        for a in self.streets:
            self.ground.add_line(ROAD, a.points, a.half)
        way = self.__link(self.streets, roads) if roads else None
        if way:
            self.streets.append(way)
        return True

    def lay_lanes(self):
        """A town's side streets and the lanes that close its blocks, round the
        market and the church."""
        r = self.rules
        arms = list(self.streets)
        if self.rural or not arms:
            return
        # the main axis: the two arms that run on into each other best
        yaw_of = [_out(a) for a in arms]
        axis = max(range(len(arms)), key=lambda i: max([abs(_way(yaw_of[i], yaw_of[j])) for j in range(len(arms)) if j != i] or [0.0]))
        yaw = yaw_of[axis]
        block, deep = r["street_block_m"], r["street_deep_m"]
        # the side streets across the axis, then the lanes along it
        n = max(1, int(self.reach * 0.8 // block))
        for i in range(-n, n + 1):
            x, z = _turn(i * block + self.rng.uniform(-8, 8), 0.0, yaw)
            x, z = x + self.mid[0], z + self.mid[1]
            near = self.__nearest_on(arms, x, z)
            if math.dist(near, (x, z)) > 0.6 * block:
                continue   # the main street does not go so far: another starts there already
            for side in (90.0, -90.0):
                way = yaw + side + self.rng.uniform(-9, 9)
                if any(abs(_way(way, a)) < 32.0 for a in yaw_of) and abs(i) < 1:
                    continue   # a road already goes that way
                # as far as the outer lane it closes the blocks of
                self.__lane(near, way, max(self.reach * (1.0 - 0.45 * abs(i) / n), 2.0 * deep + 12.0), 1 if i == 0 else 2)
        for side in (1.0, -1.0):
            for row in (1, 2):
                x, z = _turn(0.0, side * row * deep, yaw)
                x, z = x + self.mid[0], z + self.mid[1]
                for way in (0.0, 180.0):
                    self.__lane((x, z), yaw + way + self.rng.uniform(-5, 5), self.reach * (0.86 if row == 1 else 0.6), 2)

        self.__tie()

    def __tie(self):
        """Every side street and lane led to a main street, through others where need be, each
        after the one it joins; one out of reach of them all is joined by a lane of its own, or
        is no street."""
        tied, left = [s for s in self.streets if s.rank == 0], [s for s in self.streets if s.rank > 0]
        first = 0
        while left:
            for o in tied[first:]:
                for s in list(left):
                    at = _meet(s, o)
                    if at:
                        s.joins = (o, *at)
                        left.remove(s)
                        tied.append(s)
                first += 1
            if first < len(tied):
                continue
            link = self.__link(left, tied)
            if link is None:
                if not any(s.rank for s in tied):   # a road along a cliff: its town stands apart from it
                    tied += left
                break
            left.append(link)
            first = 0
        self.streets = tied

    def __link(self, left, tied):
        """The shortest straight lane from a street of `left` to one of `tied`, None with none
        under two blocks long that a street can take. The last steps to a road along a river
        are its bank."""
        ways = sorted((math.dist(p, q), p, q, o.half + 10.0) for s in left for p in s.points for o in tied for q in o.points
                      if math.dist(p, q) < 2.0 * self.rules["street_block_m"])
        for steep in (self.rules["street_lane_grade_max"], self.rules["house_max_slope"]):
            for far, p, q, bank in ways:
                n = max(int(math.ceil(far / 6.0)), 1)
                pts = [(p[0] + (q[0] - p[0]) * i / n, p[1] + (q[1] - p[1]) * i / n) for i in range(n + 1)]
                if all(math.dist(c, q) < bank or self.passable(*c) for c in pts) and all(
                        abs(self.height_at(*c) - self.height_at(*d)) <= steep * far / n for c, d in zip(pts, pts[1:])):
                    return Street(pts, self.rules["street_lane_half_m"], 2)
        return None

    def __lane(self, at, yaw, length, rank):
        half = self.rules["street_side_half_m" if rank == 1 else "street_lane_half_m"]
        dx, dz = _turn(12.0, 0.0, yaw)
        while length > 0.0 and not self.passable(*at):   # past the church, the market or the water
            at, length = (at[0] + dx, at[1] + dz), length - 12.0
        s = self.__draw(at, yaw, length, half, rank)
        if s is not None and len(s.points) > 2:
            self.streets.append(s)

    def __draw(self, at, yaw, length, half, rank):
        """A street that wanders a little, bends along the slope where straight on
        climbs too steeply, and stops at water, at a climb no bend avoids or at `length`."""
        most = self.rules["street_grade_max" if rank < 2 else "street_lane_grade_max"]
        x, z = at
        pts, way, gone = [(x, z)], yaw, 0.0
        while gone < length:
            way += self.rng.uniform(-6, 6) + 0.2 * _way(way, yaw)
            step = 12.0
            here, best = self.height_at(x, z), None
            for bend in (0.0, 12.0, -12.0, 24.0, -24.0, 36.0, -36.0):
                dx, dz = _turn(step, 0.0, way + bend)
                grade = abs(self.height_at(x + dx, z + dz) - here) / step
                if abs(_way(yaw, way + bend)) > 55.0 or grade > most \
                        or not (self.passable(x + 0.5 * dx, z + 0.5 * dz) and self.passable(x + dx, z + dz)):
                    continue
                cost = abs(bend) / 36.0 + 2.0 * max(grade / most - 0.5, 0.0)
                if best is None or cost < best[0]:
                    best = (cost, way + bend, dx, dz)
            if best is None:
                break
            _cost, way, dx, dz = best
            x, z, gone = x + dx, z + dz, gone + step
            if math.dist((x, z), self.mid) > self.reach:
                break
            pts.append((x, z))
        return Street(pts, half, rank) if len(pts) > 1 else None

    def __free_spot(self):
        """The nearest spot to the settlement's point where a street can lie, itself if
        none is in reach (the point may be in a river, on the shore, off a cliff)."""
        for r in np.arange(0.0, self.reach, 12.0):
            n = max(int(2.0 * math.pi * r / 12.0), 1)
            for i in range(n):
                x, z = _turn(r, 0.0, 360.0 * i / n)
                if self.passable(x, z) and all(self.passable(x + dx, z + dz) for dx, dz in ((15, 0), (-15, 0), (0, 15), (0, -15))):
                    return (x, z)
        return (0.0, 0.0)

    def __arms(self):
        """The drawn roads that pass, as streets out from the point of theirs nearest
        the settlement's; its middle moves there."""
        out = []
        runs = [([(p[0], p[1]) for p in run], half) for run, half in self.ground.courses_near(ROAD, 0.0, 0.0, self.reach * 1.5, 8.0)]
        close = [min(run, key=lambda p: math.hypot(*p)) for run, _half in runs if run]
        if not close:
            return out
        self.mid = min(close, key=lambda p: math.hypot(*p))
        if math.hypot(*self.mid) > 0.45 * self.reach:
            self.mid = (0.0, 0.0)
            return out
        for pts, half in runs:
            near = min(range(len(pts)), key=lambda i: math.dist(pts[i], self.mid))
            if math.dist(pts[near], self.mid) > 40.0:
                continue
            for part in (pts[near::-1], pts[near:]):
                if len(part) > 4 and math.dist(part[0], part[-1]) > 40.0:
                    out.append(Street(part, half, 0))
        return out

    def nearest_main(self, x, z):
        """The point of the main streets nearest a spot; the spot itself where there is none."""
        main = [s for s in self.streets if s.rank == 0]
        return self.__nearest_on(main, x, z) if main else (x, z)

    def lead_up(self, gate):
        """A side street from a castle's `gate` to the main street, by the shortest line that meets
        no building and no river; it stays whole."""
        main = sorted({p for s in self.streets if s.rank == 0 for p in s.points}, key=lambda p: (math.dist(p, gate), p))
        half = self.rules["street_side_half_m"]
        for to in main:
            n = max(int(math.dist(gate, to) // 12.0), 1)
            way = [(gate[0] + (to[0] - gate[0]) * i / n, gate[1] + (to[1] - gate[1]) * i / n) for i in range(n + 1)]
            if all(self.ground.clear(x, z, (half, half), 0.0, {BUILDING: 0.5, RIVER: 0.0, SQUARE: 0.0}) for x, z in way[1:]):
                self.streets.append(Street(way, half, 1))
                self.__whole.append(self.streets[-1])
                return

    def fortified(self, rules, rows, centre, within=()):
        """The wall round `rows`, by `rules` (bake_houses.fortify), whatever the place's features say."""
        return bake_houses.fortify(dict(self.burg, features="walls"), rows, rules, self.types, self.__land, self.__k, self.__vw, self.__vh,
                                   self.ground, height=self.__height, centre=centre, within=within)

    def __nearest_on(self, arms, x, z):
        return min((p for a in arms for p in a.points), key=lambda p: math.hypot(p[0] - x, p[1] - z))

    def __level_way(self):
        """The way along the slope at the middle, where a street keeps its height."""
        def at(dx, dz):
            return self.height_at(self.mid[0] + dx, self.mid[1] + dz)
        gx, gz = at(60, 0) - at(-60, 0), at(0, 60) - at(0, -60)
        return math.degrees(math.atan2(-gz, gx)) if abs(gx) + abs(gz) > 0.5 else float(self.rng.uniform(0, 180))

    # -- what stands on them ---------------------------------------------------

    def lay_market(self):
        """The market beside the main street at the middle, and the church on its far side, its
        front to the market: the minster where the place is to have it (`minster`, minsters) and
        it finds the room."""
        # a capital's market has a city's church; its palace stands apart (lay_castle)
        name = bake_houses._pick_landmark(self.types, "city" if self.group == "capital" else self.group, self.code)
        if name is None:
            return False
        return bool(self.burg.get("minster") and self.__lay_church(MINSTER, False)) or self.__lay_church(name, True)

    def __lay_church(self, name, anywhere):
        """The church `name` and its market. `anywhere`: off every street, and without a market,
        rather than not at all."""
        r = self.rules
        half = bake_houses.half_extents(self.types[name])
        size = float(r["street_market_%s_m" % ("village" if self.rural else "town" if self.group == "town" else "city")]) * 0.5
        if self.__has("square"):
            size = max(size, 0.5 * float(r["street_market_hall_m"]))
        main = [s for s in self.streets if s.rank == 0]
        spots = []
        for s in main:
            for x, z, yaw, _gone in s.walk(10.0):
                for side in (90.0, -90.0):
                    spots.append((math.dist((x, z), self.mid), x, z, yaw, side, s.half))
        gaps = {ROAD: 2.0, RIVER: 6.0, BUILDING: 6.0}
        def order(c):
            """The nearest to the middle first, the church's higher ground worth a walk."""
            up = _turn(c[5] + 1.44 * size + half[0], 0.0, c[3] + c[4])
            return c[0] - r["street_church_rise_worth"] * (self.height_at(c[1] + up[0], c[2] + up[1]) - self.height_at(*self.mid))
        spots.sort(key=lambda c: (order(c), c))
        fall = r["house_landmark_max_drop_m"]
        # A town on a slope or a spit has a small market, or none and its church on the street:
        # it never goes without its church.
        for room, allow, near in ((1.0, fall, 0.45), (1.0, 2.5 * fall, 0.45), (0.5, 2.5 * fall, 0.45),
                                  (0.5, 2.5 * fall, 1.0), (0.0, 2.5 * fall, 1.0), (0.0, 6.0 * fall, 1.0)):
            if not (room or anywhere):
                break
            deep, long = size * room * 0.72, size * room
            for away, x, z, yaw, side, wide in spots:
                if away > near * self.reach:
                    continue
                face = yaw + side + 180.0   # the church looks back over the market to the street
                mx, mz = _turn(-(wide + deep), 0.0, face)
                lx, lz = _turn(-(wide + 2.0 * deep + half[0] + 4.0), 0.0, face)
                if not self.buildable(x + lx, z + lz, half, face, gaps, allow):
                    continue
                if room and not self.buildable(x + mx, z + mz, (size * room * 0.7, long), face, {ROAD: 0.0, RIVER: 6.0}, allow):
                    continue
                if room:
                    self.ground.add_rect(SQUARE, x + mx, z + mz, (deep, long), face)
                    self.market = (x + mx, z + mz, deep, long, face)
                self.add(name, x + lx, z + lz, face, 1.0, bake_houses.landmark_height_scale(self.types[name], r), half)
                return True
        if not anywhere:
            return False
        # no room on any street (a spit, a strip between a road and a river): the nearest free
        # ground, its front to the middle
        for r_m in np.arange(half[0], self.reach * 1.4, 12.0):
            for turn in range(0, 360, 15):
                x, z = _turn(float(r_m), 0.0, float(turn))
                x, z = x + self.mid[0], z + self.mid[1]
                if self.buildable(x, z, half, turn + 180.0, {ROAD: 1.0, RIVER: 4.0, BUILDING: 6.0}, 6.0 * fall):
                    self.add(name, x, z, turn + 180.0, 1.0, bake_houses.landmark_height_scale(self.types[name], r), half)
                    return True
        return False

    def market_side(self):
        """How far from the market's middle line its sides are free for a building: beside the market,
        and beside the whole front of a minster, before which nothing stands but the market."""
        front = next((bake_houses.half_extents(self.types[MINSTER])[1] for q in self.rows if q["type"] == MINSTER), 0.0)
        return max(self.market[3], front)

    def keep_front(self):
        """The ground beside a market narrower than the minster behind it stays free of houses."""
        if not self.market:
            return
        x, z, hd, hw, face = self.market
        bare = 0.5 * (self.market_side() - hw)
        for side in (1.0, -1.0) if bare > 0.0 else ():
            ox, oz = _turn(0.0, side * (hw + bare), face)
            self.ground.add_rect(BUILDING, x + ox, z + oz, (hd, bare), face)

    def __has(self, quarter):
        """Whether this town is great enough for a building of its market's own: `hall` at its
        head, `square` on it (map3d_quarters.csv)."""
        return not self.rural and (self.group != "town" or float(self.burg.get("population") or 0) >= self.rules["street_%s_people" % quarter])

    def lay_halls(self):
        """The town hall at one head of the market, its front to it, or over the street from it
        where neither head has the room; the market hall on the market by the other head, across
        it, which leaves the middle and the rest to the great fire. A market too small for both
        has the town hall alone."""
        if not self.market:
            return
        r = self.rules
        # a stream of its own: the rest of the town falls as it would without them
        rng = np.random.default_rng(bake_houses._seed(self.code + "|halls"))
        x, z, hd, hw, face = self.market
        allow = 0.5 * r["house_landmark_max_drop_m"]   # half a church's length, half its fall
        head = 1.0 if rng.random() < 0.5 else -1.0
        name = bake_houses._pick(rng, self.build, "house", self.group, "hall") if self.__has("hall") else None
        if name is not None:
            half = bake_houses.half_extents(self.types[name])
            side = self.market_side()
            spots = [(0.0, h * (side + half[0] + 1.0), face - 90.0 * h, h) for h in (head, -head)]
            spots += [(hd + 2.0 * r["street_main_half_m"] + half[0] + 1.0, h * off, face + 180.0, h)
                      for off in ((0.0, 0.5 * hw, hw) if side == hw else (side + half[1] + 1.0,)) for h in (head, -head)]
            for ahead, across, yaw, h in spots:
                ox, oz = _turn(ahead, across, face)
                if self.buildable(x + ox, z + oz, half, yaw, {ROAD: 0.3, RIVER: r["house_river_clear_m"], BUILDING: 2.0, SQUARE: 0.5}, allow):
                    self.add(name, x + ox, z + oz, yaw, 1.0, 1.0, half)
                    head = h
                    break
        name = bake_houses._pick(rng, self.build, "house", self.group, "square") if self.__has("square") else None
        if name is None or 2.0 * hw < r["street_market_hall_m"] - 0.1:
            return
        half = bake_houses.half_extents(self.types[name])
        for h in (-head, head):
            ox, oz = _turn(0.0, h * (hw - r["street_square_edge_m"] - half[0]), face)
            if self.buildable(x + ox, z + oz, half, face - 90.0 * h, {ROAD: 2.0, RIVER: 6.0, BUILDING: 6.0}, allow):
                self.add(name, x + ox, z + oz, face - 90.0 * h, 1.0, 1.0, half)
                return

    def lay_lone(self):
        """In some villages one lone building, a dovecote, behind a house at the edge."""
        if self.group != "village":
            return
        rng = np.random.default_rng(bake_houses._seed(self.code + "|lone"))
        if rng.random() >= self.rules["street_lone_share"]:
            return
        name = bake_houses._pick(rng, self.build, "barn", self.group, "lone")
        if name is None:
            return
        half = bake_houses.half_extents(self.types[name])
        homes = [q for q in self.rows if self.types[q["type"]]["role"] == "house"]
        homes.sort(key=lambda q: (-math.dist((q["x_m"], q["z_m"]), self.mid), q["rank"]))
        for q in homes[:8]:
            back = taken_ground.drawn_half(q, self.types)[0] + half[0]
            for yard, across in ((12.0, 16.0), (12.0, -16.0), (22.0, 0.0), (30.0, 0.0)):
                ox, oz = _turn(-(back + yard), across, q["yaw_deg"])
                x, z = q["x_m"] + ox, q["z_m"] + oz
                if self.buildable(x, z, half, q["yaw_deg"], {ROAD: 3.0, RIVER: 8.0, BUILDING: 4.0, SQUARE: 2.0}):
                    self.add(name, x, z, q["yaw_deg"], 1.0, 1.0, half)
                    return

    def lay_castle(self):
        """A capital's palace: on the highest ground near the edge of the town, its
        front to the market, a street up to it."""
        if self.group != "capital":
            return
        name = bake_houses._pick_landmark(self.types, self.group, self.code)
        half = bake_houses.half_extents(self.types[name])
        mx, mz = self.market[:2] if self.market else self.mid
        spots = []
        for share in (0.5, 0.62, 0.75, 0.9):
            for turn in range(0, 360, 12):
                x, z = _turn(share * self.reach + half[0] * 0.5, 0.0, float(turn))
                spots.append((self.height_at(mx + x, mz + z) - 0.02 * self.reach * share, mx + x, mz + z, turn + 180.0))
        for allow in (r * self.rules["house_landmark_max_drop_m"] for r in (1.0, 2.5, 5.0)):
            for _up, x, z, face in sorted(spots, reverse=True):
                if self.buildable(x, z, half, face, {ROAD: 6.0, RIVER: 10.0, BUILDING: 14.0, SQUARE: 10.0}, allow):
                    self.add(name, x, z, face, 1.0, bake_houses.landmark_height_scale(self.types[name], self.rules), half)
                    self.castle = self.rows[-1]
                    fx, fz = _turn(half[0] + 4.0, 0.0, face)
                    gate = (x + fx, z + fz)
                    main = [s for s in self.streets if s.rank == 0]
                    if main:
                        to = self.__nearest_on(main, *gate)
                        n = max(int(math.dist(gate, to) // 12.0), 1)
                        way = [(gate[0] + (to[0] - gate[0]) * i / n, gate[1] + (to[1] - gate[1]) * i / n) for i in range(n + 1)]
                        self.streets.append(Street(way, self.rules["street_side_half_m"], 1))
                    # the settlement's first row is its greatest building
                    self.rows.insert(0, self.rows.pop())
                    for i, q in enumerate(self.rows):
                        q["rank"] = i
                    return

    def add(self, name, x, z, yaw, scale, tall, half, stretch=1.0):
        self.ground.add_rect(BUILDING, x, z, half, yaw)
        self.rows.append({"burg_code": self.code, "rank": len(self.rows), "x_m": round(float(x), 2), "z_m": round(float(z), 2),
                          "yaw_deg": round(float(yaw) % 360.0, 2), "type": name, "stretch": round(float(stretch), 3),
                          "scale": round(float(scale), 3), "height_scale": round(float(tall), 3)})

    def __quarter(self, x, z, yaw, side, s, d):
        """What part of the settlement a plot at (x, z) on `side` of street `s`, `d` metres
        from the market, belongs to: a column of map3d_quarters.csv."""
        if self.rural:
            return "village"
        r = self.rules
        hx, hz = _turn(-(s.half + 12.0), 0.0, yaw - side * 90.0)
        vx, vz = self.__cx + (x + hx) / VERTEX_M, self.__cy + (z + hz) / VERTEX_M
        if not bake_houses._dry(self.__land, vx, vz, self.__vw, self.__vh, r["street_water_m"]) \
                or not self.ground.clear(x + hx, z + hz, (0.0, 0.0), 0.0, {RIVER: r["street_water_m"]}):
            return "water"
        # a corner house has its second front on its left as it looks at the street
        cx, cz = _turn(-(s.half + 8.0), r["street_corner_m"], yaw - side * 90.0)
        if s.rank < 2 and any(o is not s and o.rank < 2 and math.dist(p, (x + cx, z + cz)) < o.half + 7.0
                              for o in self.streets for p in o.points):
            return "corner"
        if d < r["street_market_reach"] * self.reach:
            return "market"
        return "edge" if d > r["street_edge_from"] * self.reach else "street"

    def __house_for(self, quarter, last, tables):
        """A type for a plot in `quarter`, seldom the one that stands next to it; where a
        settlement builds none there, a street's or an edge's."""
        name = None
        for q in (quarter, "street", "edge"):
            for _ in range(3):
                name = bake_houses._pick(self.rng, self.build, "house", self.group, q, tables)
                if name is None or name != last:
                    break
            if name is not None:
                break
        return name

    def lay_houses(self):
        """Along the market's sides, then the streets: a plot to a house, from the
        middle outward, wall to wall in the core and with gaps toward the edge;
        where the plot is deep enough a shed stands at the back of its yard."""
        r = self.rules
        mx, mz = self.market[:2] if self.market else self.mid
        for s in self.streets:   # no house on a street
            if s.rank > 0:
                self.ground.add_line(SQUARE, s.points, s.half)
        fronts = []
        if self.market:
            x, z, hd, hw, face = self.market
            for ahead, across, out in ((0.0, hw, 90.0), (0.0, -hw, -90.0)):
                ox, oz = _turn(ahead, across, face)
                line_yaw = face + out + 90.0
                a, b = _turn(-hd, 0.0, line_yaw), _turn(hd, 0.0, line_yaw)
                fronts.append((0.0, Street([(x + ox + a[0], z + oz + a[1]), (x + ox + b[0], z + oz + b[1])], 0.0, 0), (1.0, -1.0)))
        fronts += [(12.0 * s.rank, s, (1.0, -1.0)) for s in self.streets if s.built]
        todo = []
        for extra, s, sides in fronts:
            for side in sides:
                for x, z, yaw, _gone in s.walk(1.5):
                    d = math.hypot(x - mx, z - mz)
                    if d < self.reach * (1.0 if s.rank else 1.35):
                        todo.append((d + extra * 2.0, x, z, yaw, side, s))
        todo.sort(key=lambda c: c[:5])
        tables, count = {}, 0
        edge = {}   # after a gap, a street's side is left free up to here
        last = {}   # the type set last on a street's side
        for d, x, z, yaw, side, s in todo:
            if count >= self.target:
                break
            t = float(np.clip(d / self.reach, 0.0, 1.0))
            skip = edge.get((id(s), side))
            if skip and math.hypot(x - skip[0], z - skip[1]) < skip[2]:
                continue
            name = self.__house_for(self.__quarter(x, z, yaw, side, s, d), last.get((id(s), side)), tables)
            if name is None:
                break
            st = float(self.types[name].get("stretch") or 0.0)
            stretch = 1.0 + float(self.rng.uniform(-st, 0.3 * st))
            hd, hw = bake_houses.half_extents(self.types[name])
            hw *= stretch
            face = yaw - side * 90.0
            back = s.half + hd + (r["street_front_m"] if self.rural else 0.4) + float(self.rng.uniform(0.0, 0.8))
            turn = float(self.rng.normal(0.0, 4.0 if self.rural else 1.2))
            hx, hz = _turn(-back, 0.0, face)
            gap = r["street_gap_village_m"] if self.rural else 0.35
            if not self.buildable(x + hx, z + hz, (hd, hw), face + turn, {ROAD: 0.3, RIVER: r["house_river_clear_m"], BUILDING: gap, SQUARE: 0.2}):
                continue
            last[(id(s), side)] = name
            tall = 1.05 - 0.1 * t + float(self.rng.uniform(-0.05, 0.05))
            self.add(name, x + hx, z + hz, face + turn, 1.0, float(np.clip(tall, r["house_height_min"], r["house_height_max"])), (hd, hw), stretch)
            count += 1
            if self.rng.random() < (0.55 if self.rural else 0.04 + 0.5 * max(t - 0.45, 0.0)):
                edge[(id(s), side)] = (x, z, hw + float(self.rng.uniform(10.0, 26.0)))
            if self.rng.random() < self.barns * (r["street_shed_village"] if self.rural else r["street_shed_town"] if t < 0.6 else 0.0):
                self.__shed(x, z, face, back + hd)

    def trim_lanes(self):
        """Each side street and lane is as long as it has houses or streets joined to it; one
        with neither is no street."""
        homes = [(q["x_m"], q["z_m"]) for q in self.rows if self.types[q["type"]]["role"] == "house"]
        if self.castle is not None:   # the way up to the palace stays whole
            fx, fz = _turn(bake_houses.half_extents(self.types[self.castle["type"]])[0] + 4.0, 0.0, self.castle["yaw_deg"])
            homes.append((self.castle["x_m"] + fx, self.castle["z_m"] + fz))
        used = {id(s): [] for s in self.streets}   # the points each street is needed at
        keep = []
        for s in reversed(self.streets):   # a street stands before those that join it
            if s.rank > 0 and s not in self.__whole:
                on = used[id(s)] + [i for i, (x, z) in enumerate(s.points)
                                    if any(math.hypot(x - hx, z - hz) < s.half + 17.0 for hx, hz in homes)]
                if len(on) < 2:
                    continue
                if s.joins:
                    other, mine, theirs = s.joins
                    on += (mine - 1, mine)
                    used[id(other)] += (theirs - 1, theirs)
                s.points = s.points[min(on):max(on) + 1]
            keep.append(s)
        self.streets = keep[::-1]

    def middle(self):
        """The middle of the town's houses, where its wall is drawn round."""
        return middle_of(self.rows)

    def lay_suburb(self, wall):
        """A few houses along each road outside its gate, sparser as they go."""
        gates = [q for q in wall if q["type"] == "wall_gate"]
        for q in wall:
            self.ground.add_rect(BUILDING, q["x_m"], q["z_m"], bake_houses.half_extents(self.types[q["type"]]), q["yaw_deg"])
        mx, mz = self.middle()
        tables, first = {}, len(self.rows)
        for s in self.streets:
            if s.rank or not gates:
                continue
            g = min(gates, key=lambda q: min(math.hypot(x - q["x_m"], z - q["z_m"]) for x, z in s.points))
            out = math.hypot(g["x_m"] - mx, g["z_m"] - mz)
            for side in (1.0, -1.0):
                free = 14.0
                for x, z, yaw, _gone in s.walk(2.0):
                    far = math.hypot(x - g["x_m"], z - g["z_m"])
                    if math.hypot(x - mx, z - mz) < out or far < free or far > self.rules["street_suburb_m"]:
                        continue
                    name = bake_houses._pick(self.rng, self.build, "house", self.group, "edge", tables)
                    hd, hw = bake_houses.half_extents(self.types[name])
                    face = yaw - side * 90.0
                    hx, hz = _turn(-(s.half + hd + 2.0), 0.0, face)
                    if self.buildable(x + hx, z + hz, (hd, hw), face, {ROAD: 0.3, RIVER: 4.0, BUILDING: 2.0, SQUARE: 0.2}):
                        self.add(name, x + hx, z + hz, face + float(self.rng.normal(0, 3)), 0.95, 0.85, (hd, hw))
                        free = far + 2 * hw + float(self.rng.uniform(2.0, 10.0 + 0.3 * far))
        return self.rows[first:]

    def __shed(self, x, z, face, front):
        name = bake_houses._pick(self.rng, self.types, "barn", self.group, "village" if self.rural else "street")
        if name is None:
            return
        hd, hw = bake_houses.half_extents(self.types[name])
        scale = 0.8 if name == "byre" else 1.0
        half = (hw * scale, hd * scale)   # its long side down the plot
        for yard in ((26.0, 18.0) if self.rural else (14.0, 8.0)):
            sx, sz = _turn(-(front + yard + half[0]), 0.0, face)
            if self.buildable(x + sx, z + sz, half, face, {ROAD: 2.0, RIVER: 4.0, BUILDING: 1.5, SQUARE: 1.0}):
                self.add(name, x + sx, z + sz, face + 90.0, scale, 0.9, (hd * scale, hw * scale))
                return


def _out(street):
    """The way, a yaw, a street sets out."""
    a, b = street.points[0], street.points[min(4, len(street.points) - 1)]
    return math.degrees(math.atan2(b[0] - a[0], b[1] - a[1]))


def _meet(s, o):
    """Where street `s` touches `o`, nearest their starts: the ends of the two stretches, or None."""
    p, q, near = np.array(s.points), np.array(o.points), s.half + o.half
    # only stretches whose middles are near enough to touch
    mp, mq = 0.5 * (p[:-1] + p[1:]), 0.5 * (q[:-1] + q[1:])
    lp, lq = np.hypot(*(p[1:] - p[:-1]).T), np.hypot(*(q[1:] - q[:-1]).T)
    close = np.hypot(*(mp[:, None] - mq[None]).transpose(2, 0, 1)) < near + 0.5 * (lp[:, None] + lq[None])
    for m, n in sorted(np.argwhere(close).tolist(), key=lambda c: (sum(c), c)):
        (ax, az), (bx, bz) = s.points[m], s.points[m + 1]
        if taken_ground.rect_segment_m(0.5 * (ax + bx), 0.5 * (az + bz), (0.5 * lp[m], 0.0),
                                       math.degrees(math.atan2(bx - ax, bz - az)), o.points[n], o.points[n + 1]) < near:
            return m + 1, n + 1
    return None


def _way(a, b):
    """The turn from yaw `a` to yaw `b`, -180..180."""
    return (b - a + 180.0) % 360.0 - 180.0


def river_line(rivers, origin):
    """The rivers of rivers.json as one array (n x 4), a point a vertex: x, y in vertices, the
    water's height, half its width in metres."""
    out = [np.zeros((0, 4))]
    for r in rivers:
        p = np.asarray(r["points"], dtype=np.float64)
        along = np.concatenate([[0.0], np.cumsum(np.hypot(*np.diff(p[:, :2], axis=0).T))])
        at = np.arange(0.0, along[-1] + VERTEX_M, VERTEX_M)
        x, z, water, width = (np.interp(at, along, p[:, c]) for c in range(4))
        out.append(np.stack([(x - origin[0]) / VERTEX_M, (z - origin[1]) / VERTEX_M, water, 0.5 * width], 1))
    return np.concatenate(out)


def ease_ground(burg, rules, land, height, k, reach, keep=None, line=None):
    """The shelf a settlement stands on, cut and filled into `height` in place: within
    `reach` metres of its middle the ground becomes the plane that fits it, no steeper
    than street_ground_grade_max, with street_ground_relief of its own rise and fall
    left on it, and it eases back to the hillside over street_ground_blend times the
    reach. The shore, and a river and its banks (`keep`, 0..1), stay as they are, and so does
    the valley beside a river (`line`: river_line), full street_river_bank_m from its water: no
    ground is cut lower than street_river_over_m over the water next to it, and the town falls
    with its river. -> the largest cut or fill, metres."""
    cx, cy = float(burg["x"]) * k, float(burg["y"]) * k
    blend = max(rules["street_ground_blend"] * reach, VERTEX_M)
    n = int(math.ceil((reach + blend) / VERTEX_M))
    y0, y1 = max(int(cy) - n, 0), min(int(cy) + n + 2, height.shape[0])
    x0, x1 = max(int(cx) - n, 0), min(int(cx) + n + 2, height.shape[1])
    part = height[y0:y1, x0:x1]
    zz, xx = np.mgrid[y0:y1, x0:x1].astype(np.float64)
    xx, zz = (xx - cx) * VERTEX_M, (zz - cy) * VERTEX_M
    far = np.hypot(xx, zz)
    # whole inland, nothing at the shore, so the beach keeps its height
    free = np.clip(landform.mean_round(land[y0:y1, x0:x1].astype(np.float64), 3) * 2.5 - 1.5, 0.0, 1.0) * land[y0:y1, x0:x1]
    if keep is not None:
        free = free * (1.0 - np.clip(keep[y0:y1, x0:x1], 0.0, 1.0))
    core = (free > 0.5) & (far <= reach)
    if core.sum() < 6:
        return 0.0
    fit = np.linalg.lstsq(np.stack([xx[core], zz[core], np.ones(core.sum())], 1), part[core].astype(np.float64), rcond=None)[0]
    if not np.isfinite(fit).all():
        return 0.0
    grade = math.hypot(fit[0], fit[1])
    ease = min(1.0, rules["street_ground_grade_max"] / max(grade, 1e-6))
    # past the reach the plane runs level, so the blend does not climb away with it
    hold = np.minimum(1.0, reach / np.maximum(far, 1e-6))
    lean = (fit[0] * xx + fit[1] * zz) * hold
    old = lean + fit[2]
    # rough ground keeps a smaller share of itself: a shelf, not a scree
    relief = min(rules["street_ground_relief"], rules["street_ground_rough_m"] / max(float((part - old)[core].std()), 1e-6))
    own = relief * np.clip(1.0 - (far - reach) / (0.3 * blend), 0.0, 1.0)   # gone by degrees past the reach: no step round the shelf
    # never cut under the sea's level: the water would stand in the streets
    new = np.maximum(lean * ease + fit[2] + own * (part - old), rules["sea_y_m"] + rules["bank_over_sea_m"])
    t = np.clip(1.0 - (far - reach) / blend, 0.0, 1.0)
    t = t * t * (3.0 - 2.0 * t) * free
    moved = (new - part) * t
    if line is not None:
        line = line[(line[:, 0] >= x0 - n) & (line[:, 0] <= x1 + n) & (line[:, 1] >= y0 - n) & (line[:, 1] <= y1 + n)]
    if line is not None and len(line):
        off, water = np.empty(part.shape), np.empty(part.shape)
        for i in range(len(part)):   # a row at a time: the whole table would not fit the cache
            d = np.hypot(xx[i, :, None] / VERTEX_M + cx - line[:, 0], zz[i, :, None] / VERTEX_M + cy - line[:, 1]) * VERTEX_M
            near = d.argmin(1)
            off[i], water[i] = d.min(1) - line[near, 3], line[near, 2]
        bank = np.clip(off / rules["street_river_bank_m"], 0.0, 1.0)
        moved *= bank * bank * (3.0 - 2.0 * bank)
        # ...but by a river's mouth, too, the dry ground of the town stands over the sea
        moved = np.maximum(moved, (rules["sea_y_m"] + rules["bank_over_sea_m"] - part) * t * np.clip(off / VERTEX_M, 0.0, 1.0))
        moved = np.maximum(moved, np.minimum(water + rules["street_river_over_m"] - part, 0.0))
    part += moved.astype(height.dtype)
    return float(np.abs(moved).max())


def middle_of(rows):
    """The middle of the box round `rows`."""
    xs, zs = [q["x_m"] for q in rows], [q["z_m"] for q in rows]
    return (0.5 * (min(xs) + max(xs)), 0.5 * (min(zs) + max(zs)))


def wall_rules(rules):
    """The bake's rules with a street town's own numbers for its wall, which stands close round its houses."""
    return dict(rules, wall_margin_m=rules["street_wall_margin_m"], wall_dilate_bins=rules["street_wall_dilate_bins"],
                wall_smooth_passes=rules["street_wall_smooth_passes"])


def place(burg, rules, types, land, height, k, vw, vh, ground):
    """The Plan of one settlement: its `rows` as houses.csv takes them, its
    landmark first, its wall's and its `streets`."""
    plan = Plan(burg, rules, types, land, height, k, vw, vh, ground)
    plan.lay_main()
    plan.lay_market()
    plan.lay_halls()
    bake_castles.lay_belfry(plan)
    plan.keep_front()
    plan.lay_castle()
    bake_castles.lay_castle(plan)
    plan.lay_lanes()
    plan.lay_houses()
    plan.lay_lone()
    plan.trim_lanes()
    if plan.rows and "walls" in plan.features:
        plan.wall = bake_houses.fortify(burg, plan.rows, wall_rules(rules), types, land, k, vw, vh, ground, height=height, centre=plan.middle(),
                                        within=[(x, z, s.half + rules["wall_clear_m"]) for s in plan.streets if s.rank > 0 for x, z in s.points])
        if plan.wall:
            plan.lay_suburb(plan.wall)
    bake_houses.assign_variants(plan.rows, plan.code, rules, types, burg.get("people"))
    for i, q in enumerate(plan.wall):   # after every house, whichever was laid first
        q["rank"] = len(plan.rows) + i
    return plan


def reach_m(burg, rules):
    """How far from its point a settlement's houses may stand."""
    people = Plan(burg, rules, {}, None, None, 1.0, 0, 0, None)
    return people.reach


def street_rows(plan):
    """The rows of streets.csv: each street's middle line, a market's four corners."""
    out = [{"burg_code": plan.code, "rank": s.rank, "half_m": round(s.half, 1),
            "points": "|".join("%.1f %.1f" % p for p in s.points)} for s in plan.streets]
    if plan.market:
        x, z, hd, hw, face = plan.market
        ring = [_turn(a * hd, c * hw, face) for a, c in ((1, 1), (1, -1), (-1, -1), (-1, 1))]
        out.append({"burg_code": plan.code, "rank": 3, "half_m": 0.0,
                    "points": "|".join("%.1f %.1f" % (x + p[0], z + p[1]) for p in ring)})
    return out
