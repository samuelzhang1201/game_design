"""What the ships of the 3D map are built from, with the mason of the palaces and hand_house.py.

In metres, twice life size like the houses: x along the keel, the bow towards +x, y up from the
waterline (the file's origin, which the game floats on the sea), z to starboard.

  * `Lines`: a hull's shape: keel, sheer, the profiles of stem and stern, the breadth, how full a
    section is; it answers where the skin is at any place along the ship and height;
  * `Hull`: the skin laid on the lines as one closed shell: strakes outside, the rail, the inside
    down to the deck, and the deck. Clinker strakes stand out over the one below; carvel ones lie
    flush. Each strake is made of planks, laid each by itself along the oak's grain;
  * `spar`, `rope`, `post`, `plate`: the rest of the timber and the rigging;
  * `shrouds`, `top`, `parapet`, `platform`, `castle`: what stands above the hull;
  * `sail`: a cloth that bellies forward, sewn of upright widths, thin but closed;
  * `finish`: the mason's pieces on the merchants' atlas, joined to the hull.

Colour: the vertex colour darkens a strake towards its upper edge, where the next one shades it,
tints each plank a little, and stains all that is under the waterline or just above it.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402

FOLDER = os.path.join(os.path.dirname(bp.OUT), "ships")
KIT = hh.MERCHANTS
# The mason's surfaces: dark oak, lighter oak, golden oak and rope, iron.
DARK, OAK, GOLD, IRON = "door", "slate", "stone", "glass"
RED = (1749, 1018, 1840, 1144)          # the atlas's plain red: painted boards
RECTS = {DARK: "beam", OAK: "plank", GOLD: "gold", IRON: "iron"}
WET = (0.42, 0.46, 0.38)      # what the water has darkened and the weed has greened
WET_FROM, WET_TO = 0.05, 0.75 # wet below the one height, dry above the other
LIT, UNDER_LAP = 1.14, 0.36   # a clinker strake's lower edge in the light, its upper edge in the shade of the next one


def chance(*key):
    """A number from 0 to 1 that is always the same for the same place: no two planks are alike."""
    x = math.sin(sum(k * f for k, f in zip(key, (12.9898, 78.233, 37.719, 4.581)))) * 43758.5453
    return x - math.floor(x)


def unit(v):
    size = np.linalg.norm(v)
    return v / size if size > 1e-9 else v


def wetted(rgb, y):
    """A colour as it is at the height `y` over the water."""
    dry = min(max((y - WET_FROM) / (WET_TO - WET_FROM), 0.0), 1.0)
    return [c * (w + (1.0 - w) * dry) for c, w in zip(rgb, WET)]


def curve(points):
    """A smooth line through (at, value) pairs: monotone cubic, so that it never overshoots."""
    at, value = np.array(points, float).T
    step = np.diff(at)
    slope = np.diff(value) / step
    tangent = np.concatenate(([slope[0]], [0.0 if a * b <= 0.0 else 2 * a * b / (a + b) for a, b in zip(slope, slope[1:])], [slope[-1]]))

    def answer(x):
        x = min(max(x, at[0]), at[-1])
        i = min(int(np.searchsorted(at, x, "right")) - 1, len(step) - 1)
        s = (x - at[i]) / step[i]
        return float(value[i] * (1 + 2 * s) * (1 - s) ** 2 + tangent[i] * step[i] * s * (1 - s) ** 2
            + value[i + 1] * s * s * (3 - 2 * s) + tangent[i + 1] * step[i] * s * s * (s - 1))
    return answer


class Lines:
    """A hull's shape. `u` runs from the sternpost (-1) to the stem (1). `sheer(u)`: the rail's
    height; `bow(y)` and `stern(y)`: x of stem and sternpost at a height; `breadth(u)`: half the
    breadth at the rail; `full(u)`: how boxy a section is, 1 a wedge, 2 round, 3 and more flat in
    the floor with upright sides; `keel(u)`: the keel's height."""

    def __init__(self, keel, sheer, bow, stern, breadth, full):
        self.keel, self.sheer, self.bow, self.stern, self.breadth, self.full = keel, sheer, bow, stern, breadth, full

    def x(self, u, y):
        """Along the ship: u at the height y."""
        return u * self.bow(y) if u >= 0.0 else -u * self.stern(y)

    def height(self, u, t):
        """The height of the share t of a section's girth, from the keel (0) to the rail (1)."""
        low, top = self.keel(u), self.sheer(u)
        return low + (top - low) * (1.0 - math.cos(t * math.pi / 2) ** (2.0 / self.full(u)) if t < 1.0 else 1.0)

    def half(self, u, y):
        """Half the breadth at the height y."""
        low, top = self.keel(u), self.sheer(u)
        share = min(max((y - low) / (top - low), 0.0), 1.0)
        m = self.full(u)
        return self.breadth(u) * (1.0 - (1.0 - share) ** m) ** (1.0 / m)

    def at(self, u, y, side=1, out=0.0):
        """A point of the skin, `out` outside it (level)."""
        return np.array((self.x(u, y), y, side * max(self.half(u, y) + out, 0.0)))


class Hull:
    """The skin on its lines, as laid surfaces: `skin`. `strakes`: how many on a side; `lap`: how
    far each stands out over the one below (0: carvel, flush); `stations`: the places along the
    ship; `deck(u)`: the deck's height; `thick`: from the skin to the inside; `wales`: which strakes
    are the thick ones that stand out; `far`: seen from far, the rail, the inside and the deck are
    one strip each."""

    def __init__(self, lines, stations, strakes, lap, deck, thick=0.16, wood="plank", inside="plank", tone=(1.0, 1.0, 1.0),
            rail=(0.12, 0.2), planks=3, wales=(), deck_tone=(1.0, 1.0, 1.0), rows=None, far=False):
        self.lines, self.u, self.skin = lines, list(stations), []
        self.strakes, self.lap, self.tone, self.planks = strakes, lap, tone, planks
        self.wood, self.inside, self.wales = wood, inside, wales
        self.far = far
        rows = rows or [i / strakes for i in range(strakes + 1)]
        for side in (1, -1):
            for i in range(strakes):
                self.__strake(i, rows[i], rows[i + 1], side)
            self.__rail(side, rail, thick, deck)
        self.__deck(deck, thick, deck_tone)

    def __pinch(self, u):
        return 0.0 if abs(u) > 0.999 else 1.0

    def __edge(self, t, side, out):
        """A strake's edge along the ship, at the share t of the girth."""
        return np.array([self.lines.at(u, self.lines.height(u, t), side, out) * (1, 1, self.__pinch(u)) for u in self.u])

    def lay(self, low, high, wood, colour_low, colour_high, planks, key, out):
        """A strip along the ship from edge to edge, cut into planks. `out`: a way that is out."""
        k = len(low)
        along = np.gradient((low + high) / 2, axis=0)
        n = np.array([unit(np.cross(a, h - l)) for a, l, h in zip(along, low, high)])
        for i in range(k):                                     # an end where the strip has no width takes its neighbour's
            if np.linalg.norm(n[i]) < 0.5:
                n[i] = n[1] if i == 0 else n[i - 1]
        way = np.array([out(p) for p in (low + high) / 2])
        n = np.where((n * way).sum(1)[:, None] < 0.0, -n, n)
        cuts = [0]
        if planks > 1:
            shift = chance(key, 3.1) * 0.7 + 0.15
            cuts += sorted({min(max(int(round((j + shift) * (k - 1) / planks)), 1), k - 2) for j in range(planks)})
        cuts.append(k - 1)
        rect = KIT[wood][0]
        tall = np.linalg.norm(high - low, axis=1).max() * KIT[wood][1]
        room = rect[3] - rect[1] - 2 * hh.EDGE_PX
        for j, (a, b) in enumerate(zip(cuts, cuts[1:])):
            s = slice(a, b + 1)
            tint = 0.88 + 0.24 * chance(key, j, 1.7)
            length = np.linalg.norm(np.diff((low[s] + high[s]) / 2, axis=0), axis=1).sum() * KIT[wood][1]
            start = (max(rect[2] - rect[0] - 2 * hh.EDGE_PX - length, 0.0) * chance(key, j, 5.3), max(room - tall, 0.0) * chance(key, j, 9.1))
            self.skin.append(hh.band(low[s], high[s], n[s], n[s], rect, KIT[wood][1],
                [wetted([c * tint for c in colour_low], p[1]) for p in low[s]], [wetted([c * tint for c in colour_high], p[1]) for p in high[s]], start))

    def __strake(self, i, t0, t1, side):
        wale = i in self.wales
        own = self.lap + (0.1 if wale else 0.0)
        under = 0.1 if i - 1 in self.wales and not self.lap else 0.0
        low, high = self.__edge(t0, side, own), self.__edge(t1, side, 0.1 if wale and not self.lap else 0.0)
        shade = 0.72 if wale else 1.0
        tone = [c * shade for c in self.tone]
        wood = "beam" if wale and self.wood != "beam" else self.wood
        outward = lambda p: (0.0, -0.15, side)
        light, dark = (LIT, UNDER_LAP if i < self.strakes - 1 else 0.8) if self.lap else (1.04, 0.84)
        self.lay(low, high, wood, [c * light for c in tone], [c * dark for c in tone], self.planks, i * 2 + (side > 0), outward)
        step = own - under
        if i > 0 and abs(step) > 1e-6:                        # the lap: the strake's lower edge over the one below
            below = self.__edge(t0, side, under)
            self.lay(below, low, self.wood, [c * 0.4 for c in tone], [c * 0.4 for c in tone], 1, 50 + i, lambda p: (0.0, -1.0 if step > 0 else 1.0, 0.0))
        elif i == 0 and own:                                 # the garboard's edge meets the other side's on the keel
            keel = np.array([low[k] * (1, 1, 0) for k in range(len(low))])
            self.lay(keel, low, self.wood, tone, tone, 1, 40, lambda p: (0.0, -1.0, 0.0))

    def __rail(self, side, rail, thick, deck):
        over, tall = rail
        top = [self.lines.sheer(u) for u in self.u]
        run = lambda out, up: np.array([(self.lines.x(u, y), y + up, side * self.__pinch(u) * max(self.lines.half(u, y) + out, 0.02)) for u, y in zip(self.u, top)])
        tail = 0.1 if self.strakes - 1 in self.wales and not self.lap else 0.0
        edges = [self.__edge(1.0, side, tail), run(over, -tall * 0.2), run(over, tall * 0.8), run(-thick - over * 0.6, tall * 0.8), run(-thick, -tall * 0.2)]
        ways = ((0, -1, -0.3 * side), (0, 0, side), (0, 1, 0), (0, 0, -side))      # the underside faces the hull where it closes at the ends
        pale = [c * 1.12 for c in self.tone]
        if self.far:                                           # from far the rail is one plank on the edge
            edges[1:4], ways = [edges[0], edges[0], edges[4]], ((0, 0, 0), (0, 0, 0), (0, 1, -0.3 * side), (0, 0, 0))
        for j, way in enumerate(ways):
            if way == (0, 0, 0):
                continue
            self.lay(edges[j], edges[j + 1], self.wood, pale, pale, 2, 60 + j, lambda p, way=way: way)
        foot = np.array([(self.lines.x(u, deck(u)), deck(u), side * self.__pinch(u) * max(self.lines.half(u, deck(u)) - thick, 0.02)) for u in self.u])
        inner = [c * 0.78 for c in self.tone]
        if self.far:
            self.lay(foot, edges[4], self.inside, [c * 0.65 for c in inner], inner, 1, 70 + side, lambda p: (0.0, 0.0, -side))
            return
        middle = (edges[4] + foot) / 2
        self.lay(middle, edges[4], self.inside, inner, inner, 2, 70 + side, lambda p: (0.0, 0.0, -side))
        self.lay(foot, middle, self.inside, [c * 0.55 for c in inner], [c * 0.9 for c in inner], 2, 72 + side, lambda p: (0.0, 0.0, -side))

    def __deck(self, deck, thick, tone):
        """The deck's boards run along the ship; each side of the middle is laid in widths of up to 2 m."""
        half = [self.__pinch(u) * max(self.lines.half(u, deck(u)) - thick, 0.02) for u in self.u]
        widths = 1 if self.far else max(1, math.ceil(2 * max(half) / 2.2))
        at = lambda f: np.array([(self.lines.x(u, deck(u)), deck(u), h * f) for u, h in zip(self.u, half)])
        for j in range(widths):
            shade = 0.92 + 0.12 * chance(j, 6.6)
            c = [x * shade for x in tone]
            self.lay(at(-1 + 2 * j / widths), at(-1 + 2 * (j + 1) / widths), self.inside, c, [x * 0.8 for x in c], 2, 80 + j, lambda p: (0.0, 1.0, 0.0))


def spar(m, a, b, r0, r1, sides=6, surface=OAK, middle=None):
    """A round spar from a to b, r0 and r1 its ends' radii; `middle`: its radius half way (a yard)."""
    a, b = np.array(a, float), np.array(b, float)
    along = unit(b - a)
    side = unit(np.cross(along, (0.0, 1.0, 0.0) if abs(along[1]) < 0.9 else (1.0, 0.0, 0.0)))
    up = np.cross(side, along)
    ring = lambda at, r: [at + r * (side * math.cos(math.tau * i / sides) + up * math.sin(math.tau * i / sides)) for i in range(sides)]
    rings = [ring(a, r0), ring(b, r1)] if middle is None else [ring(a, r0), ring((a + b) / 2, middle), ring(b, r1)]
    m.solid(surface, rings, smooth=True)


def rope(m, a, b, thick=0.09, surface=DARK):
    """A rope from a to b: three-sided."""
    spar(m, a, b, thick * 0.6, thick * 0.6, 3, surface)


def post(m, path, inner, outer, wide, surface=OAK, wide_out=None):
    """A stem or a sternpost along `path` (x, y): from `inner` inside the path to `outer` outside
    it, `wide` across, `wide_out` at its outer face. Out is to the right of the path."""
    pts = np.array(path, float)
    rings = []
    for i in range(len(pts)):
        d = unit(pts[min(i + 1, len(pts) - 1)] - pts[max(i - 1, 0)])
        out = np.array((d[1], -d[0]))
        a, b = pts[i] - out * inner, pts[i] + out * outer
        w, v = wide / 2, (wide_out or wide) / 2
        rings.append([(a[0], a[1], -w), (b[0], b[1], -v), (b[0], b[1], v), (a[0], a[1], w)])
    m.solid(surface, rings)


def plate(m, outline, z0, z1, surface=OAK):
    """A flat piece in the ship's length, its outline (x, y): a rudder's blade, a bracket."""
    m.solid(surface, [[(x, y, z) for x, y in outline] for z in (z0, z1)])


def shrouds(m, feet, head, rungs, thick=0.1, spread=0.25):
    """The ropes that hold a mast to one side, from `feet` along the rail up to `head`, with
    `rungs` lines tied across them to climb by."""
    feet, head = [np.array(f, float) for f in feet], np.array(head, float)
    tops = [head + np.array((spread * (i / max(len(feet) - 1, 1) - 0.5), 0.0, 0.0)) for i in range(len(feet))]
    for a, b in zip(feet, tops):
        rope(m, a, b, thick)
    for i in range(rungs):
        f = (i + 1.0) / (rungs + 1.5)
        rope(m, feet[0] + (tops[0] - feet[0]) * f, feet[-1] + (tops[-1] - feet[-1]) * f, thick * 0.75)


def top(m, at, r, tall, sides, surface=OAK):
    """A fighting top round a mast at the point `at`: a tub that widens upwards, open above."""
    bp.lathe(m, at[0], at[2], [(r * 0.62, at[1]), (r, at[1] + tall), (r * 0.84, at[1] + tall), (r * 0.52, at[1] + tall * 0.25)], sides, surface, smooth=False)


def parapet(m, points, y, tall, thick=0.16, merlon=0.0, step=1.5, surface=OAK, closed=False):
    """A boarded breastwork through `points` (x, z) standing on the height y; with `merlon` it is
    toothed, each tooth that much higher."""
    pts = [np.array(p, float) for p in points]
    for a, b in zip(pts, pts[1:] + (pts[:1] if closed else [])):
        lift = lambda p, up: (p[0], y + up, p[1])
        hh.timber(m, lift(a, tall / 2), lift(b, tall / 2), thick, tall, surface)
        if merlon:
            n = max(1, int(round(np.linalg.norm(b - a) / step)))
            for i in range(n):
                p, q = a + (b - a) * (i + 0.22) / n, a + (b - a) * (i + 0.78) / n
                hh.timber(m, lift(p, tall + merlon / 2), lift(q, tall + merlon / 2), thick, merlon, surface)


def platform(m, points, y, thick=0.24, surface=OAK):
    """A floor of boards, its outline (x, z), its top at the height y."""
    m.solid(surface, [[(x, h, z) for x, z in points] for h in (y - thick, y)])


def sail(corners, belly, widths, rows, tone, worn=0.12, hem=0.0, thick=0.05, scoop=0.0, stripe=None):
    """A cloth between its corners, head port, head starboard, foot starboard, foot port, that
    bellies out by the vector `belly`; sewn of `widths` upright cloths; `scoop`: how far the foot's
    middle is cut up. Thin, with a front, a back and its hem all round, so it is closed."""
    hp, hs, fs, fp = (np.array(c, float) for c in corners)
    belly = np.array(belly, float)
    foot = lambda s: scoop * 4 * s * (1 - s)

    def p(s, t):                                               # s across from port, t down from the head
        at = (hp * (1 - s) + hs * s) * (1 - t) + (fp * (1 - s) + fs * s) * t
        bulge = (1 - abs(2 * s - 1) ** 2.4) * math.sin(math.pi * min(t * 0.92 + 0.02, 1.0)) ** 0.8
        return at + belly * bulge + np.array((0.0, foot(s) * t * t, 0.0))
    front = unit(belly)
    out = []

    def normal(s, t):
        e = 0.03
        a = p(min(s + e, 1), t) - p(max(s - e, 0), t)
        b = p(s, min(t + e, 1)) - p(s, max(t - e, 0))
        n = unit(np.cross(a, b))
        return n if np.dot(n, front) >= 0.0 else -n
    ts = [j / rows for j in range(rows + 1)]
    rect, px = KIT["daub"][0], KIT["daub"][1]
    colour = lambda i, t, edge: [c * edge * (1 - worn * chance(i, 2.2)) * (1 - 0.16 * t * t) * (0.86 if t < 0.02 and hem else 1.0)
        * ((stripe[1][k] if stripe and i % stripe[0] == stripe[2] else 1.0)) for k, c in enumerate(tone)]
    for i in range(widths):
        s0, s1 = i / widths, (i + 1) / widths
        for way, off in ((1.0, 0.0), (-1.0, -thick)):
            low = np.array([p(s0, t) + front * off for t in ts])
            high = np.array([p(s1, t) + front * off for t in ts])
            n0, n1 = np.array([normal(s0, t) for t in ts]) * way, np.array([normal(s1, t) for t in ts]) * way
            back = 0.88 if way < 0 else 1.0
            out.append(hh.band(low, high, n0, n1, rect, px, [colour(i, t, back) for t in ts], [colour(i, t, back * 0.84) for t in ts], (0.0, 20.0 * chance(i, 7.7))))
    edges = [([(i / widths, 0.0) for i in range(widths + 1)], (0, 1, 0)), ([(i / widths, 1.0) for i in range(widths + 1)], (0, -1, 0)),
        ([(0.0, t) for t in ts], tuple(unit(hp - hs))), ([(1.0, t) for t in ts], tuple(unit(hs - hp)))]
    for line, way in edges:
        a = np.array([p(*q) for q in line])
        n = np.tile(np.array(way, float), (len(line), 1))
        out.append(hh.band(a, a - front * thick, n, n, rect, px, [[c * 0.7 for c in tone]] * len(line), [[c * 0.7 for c in tone]] * len(line)))
    return hh.join(*out), p


def castle(m, shape, us, floor, flare, foot, surface=OAK):
    """A closed castle on the hull, from the rail up to the height `floor`: its sides follow the hull
    at the places `us` and lean out by `flare` at the head; `foot`: how far it starts below the
    rail. Answers its floor's outline (x, z), port side first, for a parapet."""
    low, top = [], []
    for side, way in ((-1, us), (1, us[::-1])):
        for u in way:
            y = shape.sheer(u)
            p, half = shape.at(u, y, side), shape.half(u, y)
            low.append((p[0], y - foot, side * max(half - 0.06, 0.05)))
            top.append((p[0], floor, side * (half + flare)))
    m.solid(surface, [low, top])
    return [(x, z) for x, _, z in top]


def painted(m, rect, rgb):
    """A mason's pieces, whatever their surface, on one plain rectangle of the atlas: painted boards."""
    parts = [hh.lay(o, bp.TILE_M[k], rect, 36.0) for k, o in m.out.items() if o["p"]]
    return [hh.dyed(o, rgb) for o in parts]


def finish(hull, m, tones=None, more=()):
    """The mason's timber on the merchants' atlas, each piece along its grain, with the hull and
    what else is laid already."""
    parts = (list(hull.skin) if hull else []) + list(more)
    tones = tones or {}
    for surface, name in RECTS.items():
        rect, px, _ = KIT[name]
        if not m.out[surface]["p"]:
            continue
        o = hh.lay(m.out[surface], bp.TILE_M[surface], rect, px, grain=surface != IRON)
        rgb = tones.get(surface, (1.0, 1.0, 1.0))
        parts.append(dict(o, c=[wetted([c[k] * rgb[k] for k in range(3)], p[1]) + [1.0] for c, p in zip(o["c"], o["p"])]))
    return hh.join(*parts)
