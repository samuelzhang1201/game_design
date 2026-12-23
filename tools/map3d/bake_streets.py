"""A settlement laid out by its streets (docs/design/ART_DIRECTION.md, "Places are
systems"): the drawn roads that pass are its main streets, they meet in a market,
side streets and back lanes make the blocks, and the houses stand along them wall to
wall, their yards and sheds behind. bake_houses.py's place() for the settlements laid
this way; the same frame, metres from the burg's point, +x east, +z south.

A yaw turns a building's front to (sin yaw, cos yaw). Every number is
data/screens/map3d/map3d_bake.csv's street_*.
"""
import math

import numpy as np

import bake_houses
import taken_ground
from taken_ground import BUILDING, RIVER, ROAD, SQUARE

VERTEX_M = bake_houses.VERTEX_M


class Street:
    """`points` along its middle, `half` its half width; `rank` 0 for a main street,
    1 a side street, 2 a back lane. `built` False: no house fronts it."""

    def __init__(self, points, half, rank, built=True):
        self.points, self.half, self.rank, self.built = [tuple(map(float, p)) for p in points], half, rank, built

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


def _turn(x, z, yaw):
    """(ahead, across) of a yaw to an offset."""
    (ax, az), (bx, bz) = taken_ground.axes(yaw)
    return x * ax + z * bx, x * az + z * bz


class Plan:
    """One settlement as it is laid out: its streets, its market and its rows."""

    def __init__(self, burg, rules, types, land, height, k, vw, vh, ground):
        self.burg, self.rules, self.types = burg, rules, types
        self.code, self.group = str(burg["burg_code"]), str(burg.get("group", "village"))
        self.features = set(str(burg.get("features") or "").split("|"))
        self.ground = ground
        self.rng = np.random.default_rng(bake_houses._seed(self.code + "|streets"))
        self.streets, self.rows, self.market = [], [], None
        self.__land, self.__height, self.__vw, self.__vh = land, height, vw, vh
        self.__cx, self.__cy = float(burg["x"]) * k, float(burg["y"]) * k
        self.__shore = rules["house_port_shore_min_m" if int(burg.get("is_port", 0) or 0) else "house_shore_min_m"]
        people = float(burg.get("population") or 0)
        lo, hi, few, many = (rules["street_%s_%s" % (key, self.group if self.group != "fort" else "village")]
                             for key in ("houses_min", "houses_max", "people_min", "people_max"))
        self.target = int(round(lo + (hi - lo) * float(np.clip((people - few) / max(many - few, 1.0), 0.0, 1.0)) ** 0.7))
        self.rural = self.group in ("village", "fort")
        # as far as the target would reach along a town's streets, or a village's one
        self.reach = 60.0 + (self.target * 6.5 if self.rural else 15.5 * math.sqrt(self.target))

    # -- the ground ------------------------------------------------------------

    def buildable(self, x, z, half, yaw, gaps, drop=None):
        """Whether a rectangle stands dry, level enough and clear of what is taken."""
        vx, vy = self.__cx + x / VERTEX_M, self.__cy + z / VERTEX_M
        if not bake_houses._footprint_dry(self.__land, vx, vy, half, yaw, self.__vw, self.__vh, self.__shore):
            return False
        if bake_houses._footprint_drop(self.__height, vx, vy, half, yaw, self.__vw, self.__vh) \
                > (drop or self.rules["house_max_drop_m"]):
            return False
        return self.ground.clear(x, z, half, yaw, gaps)

    def passable(self, x, z):
        """Whether a street can lie at a spot: dry, and not in a river."""
        vx, vy = self.__cx + x / VERTEX_M, self.__cy + z / VERTEX_M
        return bake_houses._dry(self.__land, vx, vy, self.__vw, self.__vh, 6.0) \
            and bake_houses._slope(self.__height, vx, vy, self.__vw, self.__vh) < self.rules["house_max_slope"] \
            and self.ground.clear(x, z, (3.0, 3.0), 0.0, {RIVER: 4.0, SQUARE: 0.0, BUILDING: 3.0})

    # -- streets ---------------------------------------------------------------

    def lay_main(self):
        """The arms the drawn roads give, or one street along the slope where none passes."""
        r = self.rules
        arms = self.__arms()
        if not arms:
            yaw = self.__level_way()
            for way in (yaw, yaw + 180.0):
                arm = self.__draw((0.0, 0.0), way, self.reach, r["street_side_half_m" if self.rural else "street_main_half_m"], 0)
                if arm is not None:
                    self.streets.append(arm)
                    self.ground.add_line(ROAD, arm.points, arm.half)
                    arms.append(arm)
        else:
            self.streets += arms

    def lay_lanes(self):
        """A town's side streets and the lanes that close its blocks, round the
        market and the church."""
        r = self.rules
        arms = list(self.streets)
        if self.rural or not arms:
            return
        # the main axis: the two arms that run on into each other best
        yaw_of = [math.degrees(math.atan2(a.points[min(4, len(a.points) - 1)][0], a.points[min(4, len(a.points) - 1)][1])) for a in arms]
        axis = max(range(len(arms)), key=lambda i: max([abs(_way(yaw_of[i], yaw_of[j])) for j in range(len(arms)) if j != i] or [0.0]))
        yaw = yaw_of[axis]
        block, deep = r["street_block_m"], r["street_deep_m"]
        # the side streets across the axis, then the lanes along it
        n = max(1, int(self.reach * 0.8 // block))
        for i in range(-n, n + 1):
            x, z = _turn(i * block + self.rng.uniform(-8, 8), 0.0, yaw)
            near = self.__nearest_on(arms, x, z)
            for side in (90.0, -90.0):
                way = yaw + side + self.rng.uniform(-9, 9)
                if any(abs(_way(way, a)) < 32.0 for a in yaw_of) and abs(i) < 1:
                    continue   # a road already goes that way
                self.__lane(near, way, self.reach * (1.0 - 0.45 * abs(i) / n), 1 if i == 0 else 2)
        for side in (1.0, -1.0):
            for row in (1, 2):
                x, z = _turn(0.0, side * row * deep, yaw)
                for way in (0.0, 180.0):
                    self.__lane((x, z), yaw + way + self.rng.uniform(-5, 5), self.reach * (0.86 if row == 1 else 0.6), 2)

    def __lane(self, at, yaw, length, rank):
        half = self.rules["street_side_half_m" if rank == 1 else "street_lane_half_m"]
        s = self.__draw(at, yaw, length, half, rank)
        if s is not None and len(s.points) > 2:
            self.streets.append(s)

    def __draw(self, at, yaw, length, half, rank):
        """A street that wanders a little and stops at water, a cliff or `length`."""
        x, z = at
        pts, way, gone = [(x, z)], yaw, 0.0
        while gone < length:
            way += self.rng.uniform(-6, 6) + 0.2 * _way(way, yaw)
            step = 12.0
            dx, dz = _turn(step, 0.0, way)
            if not self.passable(x + dx, z + dz):
                break
            x, z, gone = x + dx, z + dz, gone + step
            if math.hypot(x, z) > self.reach:
                break
            pts.append((x, z))
        return Street(pts, half, rank) if len(pts) > 1 else None

    def __arms(self):
        out = []
        for run, half in self.ground.courses_near(ROAD, 0.0, 0.0, self.reach * 1.5, 8.0):
            pts = [(p[0], p[1]) for p in run]
            near = min(range(len(pts)), key=lambda i: math.hypot(*pts[i]))
            if math.hypot(*pts[near]) > 40.0:
                continue
            for part in (pts[near::-1], pts[near:]):
                if len(part) > 4 and math.dist(part[0], part[-1]) > 40.0:
                    out.append(Street(part, half, 0))
        return out

    def __nearest_on(self, arms, x, z):
        return min((p for a in arms for p in a.points), key=lambda p: math.hypot(p[0] - x, p[1] - z))

    def __level_way(self):
        """The way along the slope at the middle, where a street keeps its height."""
        def at(dx, dz):
            return bake_houses._height_at(self.__height, self.__cx + dx / VERTEX_M, self.__cy + dz / VERTEX_M, self.__vw, self.__vh)
        gx, gz = at(60, 0) - at(-60, 0), at(0, 60) - at(0, -60)
        return math.degrees(math.atan2(-gz, gx)) if abs(gx) + abs(gz) > 0.5 else float(self.rng.uniform(0, 180))

    # -- what stands on them ---------------------------------------------------

    def lay_market(self):
        """The market beside the main street at the middle, and the church (or the
        palace) on its far side, its front to the market."""
        r = self.rules
        name = bake_houses._pick_landmark(self.types, self.group, self.code)
        if name is None:
            return False
        half = bake_houses.half_extents(self.types[name])
        size = float(r["street_market_%s_m" % ("village" if self.rural else "town" if self.group == "town" else "city")]) * 0.5
        main = [s for s in self.streets if s.rank == 0]
        spots = []
        for s in main:
            for x, z, yaw, _gone in s.walk(10.0):
                if math.hypot(x, z) > 0.45 * self.reach:
                    continue
                for side in (90.0, -90.0):
                    spots.append((math.hypot(x, z), x, z, yaw, side, s.half))
        gaps = {ROAD: 2.0, RIVER: 6.0, BUILDING: 6.0}
        for allow in (r["house_landmark_max_drop_m"], 2.5 * r["house_landmark_max_drop_m"]):
            for _d, x, z, yaw, side, wide in sorted(spots):
                face = yaw + side + 180.0   # the church looks back over the market to the street
                mx, mz = _turn(-(wide + size * 0.72), 0.0, face)
                lx, lz = _turn(-(wide + 2.0 * size * 0.72 + half[0] + 4.0), 0.0, face)
                if self.buildable(x + lx, z + lz, half, face, gaps, allow) \
                        and self.buildable(x + mx, z + mz, (size * 0.7, size), face, {ROAD: 0.0, RIVER: 6.0}, allow):
                    self.ground.add_rect(SQUARE, x + mx, z + mz, (size * 0.72, size), face)
                    self.market = (x + mx, z + mz, size * 0.72, size, face)
                    self.__add(name, x + lx, z + lz, face, 1.0, bake_houses.landmark_height_scale(self.types[name], r), half)
                    return True
        return False

    def __add(self, name, x, z, yaw, scale, tall, half, stretch=1.0):
        self.ground.add_rect(BUILDING, x, z, half, yaw)
        self.rows.append({"burg_code": self.code, "rank": len(self.rows), "x_m": round(float(x), 2), "z_m": round(float(z), 2),
                          "yaw_deg": round(float(yaw) % 360.0, 2), "type": name, "stretch": round(float(stretch), 3),
                          "scale": round(float(scale), 3), "height_scale": round(float(tall), 3)})

    def lay_houses(self):
        """Along the market's sides, then the streets: a plot to a house, from the
        middle outward, wall to wall in the core and with gaps toward the edge;
        where the plot is deep enough a shed stands at the back of its yard."""
        r = self.rules
        mx, mz = self.market[:2] if self.market else (0.0, 0.0)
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
        for d, x, z, yaw, side, s in todo:
            if count >= self.target:
                break
            t = float(np.clip(d / self.reach, 0.0, 1.0))
            skip = edge.get((id(s), side))
            if skip and math.hypot(x - skip[0], z - skip[1]) < skip[2]:
                continue
            name = bake_houses._pick(self.rng, self.types, "house", self.group, t, r, tables)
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
            tall = 1.12 - 0.3 * t + float(self.rng.uniform(-0.1, 0.1))
            self.__add(name, x + hx, z + hz, face + turn, 1.0, float(np.clip(tall, r["house_height_min"], r["house_height_max"])), (hd, hw), stretch)
            count += 1
            if self.rng.random() < (0.55 if self.rural else 0.04 + 0.5 * max(t - 0.45, 0.0)):
                edge[(id(s), side)] = (x, z, hw + float(self.rng.uniform(10.0, 26.0)))
            if self.rng.random() < (r["street_shed_village"] if self.rural else r["street_shed_town"]):
                self.__shed(x, z, face, back + hd)

    def __shed(self, x, z, face, front):
        name = "barn" if self.rural and self.rng.random() < 0.22 else "byre"
        if name not in self.types:
            return
        hd, hw = bake_houses.half_extents(self.types[name])
        scale = 1.0 if name == "barn" else 0.8
        half = (hw * scale, hd * scale)   # its long side down the plot
        for yard in ((26.0, 18.0) if self.rural else (14.0, 8.0)):
            sx, sz = _turn(-(front + yard + half[0]), 0.0, face)
            if self.buildable(x + sx, z + sz, half, face, {ROAD: 2.0, RIVER: 4.0, BUILDING: 1.5, SQUARE: 1.0}):
                self.__add(name, x + sx, z + sz, face + 90.0, scale, 0.9, (hd * scale, hw * scale))
                return


def _way(a, b):
    """The turn from yaw `a` to yaw `b`, -180..180."""
    return (b - a + 180.0) % 360.0 - 180.0


def place(burg, rules, types, land, height, k, vw, vh, ground):
    """(the rows of one settlement as bake_houses.place gives them, its landmark
    first, its streets [Street])."""
    plan = Plan(burg, rules, types, land, height, k, vw, vh, ground)
    plan.lay_main()
    plan.lay_market()
    plan.lay_lanes()
    plan.lay_houses()
    bake_houses.assign_variants(plan.rows, plan.code, rules, types)
    return plan.rows, plan.streets
