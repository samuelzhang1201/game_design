"""What the piers of the 3D map are built from, with the mason of the palaces, hand_house.py and the
ships' spars and ropes (ships/ship_parts.py).

In metres, twice life size like the houses: x out to sea, y up, z to starboard of one who walks out.
y 0 is the DECK, which the game seats `map3d_pier_deck_m` over the sea: the water stands at SEA.

  * `Yard`: the pieces as they are laid, timber on one mason and stone on another, and `boards` and
    `rock`, which carry a colour of their own; `surface` lays them all on the merchants' atlas;
  * `trestle`: one bent of piles with its cap and its braces; `deck`: its boards, one by one;
  * `quay_wall`: a wall of coursed stone round an outline, battered, under a coping;
  * `bollard`, `ladder`, `fender`, `beacon`;
  * `treadwheel_crane`: a fixed crane with one wheel, turned about its own middle;
  * `barrel`, `crate`, `sacks`, `coil`: what waits on a quay.

Colour: the vertex colour lights and weathers each board, warms the stone to that of the towns'
quays, and darkens all that the tide wets.
"""
import math
import os
import sys

import numpy as np

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "ships"))
import ship_parts as sp  # noqa: E402
from ship_parts import DARK, GOLD, IRON, OAK, bp, chance, hh  # noqa: E402
from hand_house import block, hoop, near, of, round_x, timber  # noqa: E402

SEA = -1.6                    # the water under the deck (data/screens/map3d/balance.csv, map3d_pier_deck_m)
STONE = "stone"               # the stone mason's own surface: its other three are not used
WARM = (1.06, 0.97, 0.8)      # the towns' quays are of a warmer stone than the kit's
TIDE = 0.9                    # how high over the water the tide's dark band stands


def tide(rgb, y):
    """A colour as it is at the height `y` over the deck: green and dark where the tide wets it."""
    dry = min(max((y - SEA - TIDE * 0.55) / (TIDE * 0.45), 0.0), 1.0)
    return [c * (w + (1.0 - w) * dry) for c, w in zip(rgb, (0.4, 0.45, 0.36))]


class Yard:
    """A pier's pieces as they are laid: `wood` for timber (DARK, OAK, GOLD, IRON), `stone` for
    coursed stone, `more` for what is laid with a colour of its own."""

    def __init__(self):
        self.wood, self.stone, self.more = bp.Mason(), bp.Mason(), []

    def boards(self, m, rgb, name="gold", wet=True):
        """Lay a mason's pieces, whatever their surface, on one timber of the atlas in one colour."""
        rect, px, _ = hh.MERCHANTS[name]
        for k, o in m.out.items():
            if o["p"]:
                self.more.append(self.__coloured(hh.lay(o, bp.TILE_M[k], rect, px, grain=True), rgb, wet))

    def rock(self, o):
        """A surface that is laid and coloured already."""
        self.more.append(o)

    def surface(self, warm=WARM):
        """All of it on the merchants' atlas, as one surface."""
        parts = list(self.more)
        for s, name in sp.RECTS.items():
            if self.wood.out[s]["p"]:
                rect, px, _ = hh.MERCHANTS[name]
                parts.append(self.__coloured(hh.lay(self.wood.out[s], bp.TILE_M[s], rect, px, grain=s != IRON), (1.0, 1.0, 1.0), True))
        if self.stone.out[STONE]["p"]:
            rect, px, repeat = hh.MERCHANTS["stone"]
            parts.append(self.__coloured(hh.lay(self.stone.out[STONE], bp.TILE_M[STONE], rect, px, repeat if near(2) else None), warm, True))      # from very far a wall is one picture, uncut
        return hh.join(*parts)

    def __coloured(self, o, rgb, wet):
        lit = lambda c, p: [c[k] * rgb[k] for k in range(3)]
        return dict(o, c=[(tide(lit(c, p), p[1]) if wet else lit(c, p)) + [1.0] for c, p in zip(o["c"], o["p"])])


def moved(m, turn, at):
    """A mason's pieces turned about the upright through 0 by `turn` degrees (from +z towards +x)
    and set at `at`."""
    a = math.radians(turn)
    c, s = math.cos(a), math.sin(a)
    out = bp.Mason()
    for k, o in m.out.items():
        spin = lambda v, to: [v[0] * c + v[2] * s + to[0], v[1] + to[1], -v[0] * s + v[2] * c + to[2]]
        out.out[k] = dict(o, p=[spin(p, at) for p in o["p"]], n=[spin(n, (0, 0, 0)) for n in o["n"]])
    return out


def shown(m, hidden):
    """A mason's pieces without the faces nobody can see: `hidden(normal)` says which lie against
    another piece."""
    out = bp.Mason()
    for k, o in m.out.items():
        keep = [i for i in range(0, len(o["p"]), 3) if not hidden(o["n"][i])]
        out.out[k] = {key: [v for i in keep for v in rows[i:i + 3]] for key, rows in o.items()}
    return out


def merge(m, other):
    for k, o in other.out.items():
        for key in o:
            m.out[k][key] += o[key]


def deck(yard, x0, x1, half, y=0.0, board=0.95, thick=0.2, along="x", mid=0.0):
    """A deck of boards laid across the way: `half(x)` its half breadth there. Each board has its own
    shade and its own length; from far they are laid several to a piece."""
    n = max(1, int(round((x1 - x0) / board)))
    step = (x1 - x0) / n
    for i in range(n):
        a, b = x0 + i * step + 0.025, x0 + (i + 1) * step - 0.025
        w = half((a + b) / 2) + (0.16 * (chance(i, 3.1) - 0.5) if near(0) else 0.0)
        dip = 0.03 * chance(i, 5.7) if near(0) else 0.0
        m = bp.Mason()
        if along == "x":
            block(m, a, b, y - thick, y - dip, mid - w, mid + w, GOLD)
        else:
            block(m, mid - w, mid + w, y - thick, y - dip, a, b, GOLD)
        if near(1):                                        # the boards lie side by side on a dark floor
            m = shown(m, lambda n: n[1] < -0.5 or abs(n[0 if along == "x" else 2]) > 0.5)
        shade = 0.62 + 0.26 * chance(i, 1.7)
        yard.boards(m, (shade, shade * 1.02, shade * 1.08), "gold" if chance(i, 9.2) < 0.6 else "plank")
    if near(1):
        w = min(half(x0), half(x1)) - 0.15
        for_x = (x0, x1, y - thick, y - 0.08, mid - w, mid + w)
        block(yard.wood, *(for_x if along == "x" else for_x[4:] + for_x[2:4] + for_x[:2]), DARK)


def trestle(m, at, half, foot, across=(0.0, 1.0), braces=True, rise=0.0, thick=0.62):
    """One bent: two piles that lean out towards their feet, a cap over them, a cross of braces.
    `across`: the unit vector (x, z) the bent stands along; `rise`: how far the piles stand up over
    the deck."""
    p = lambda u, y: (at[0] + across[0] * u, y, at[1] + across[1] * u)
    for s in (-1, 1):
        own = bp.Mason()
        timber(own, p(s * (half + 0.4), foot), p(s * half, rise), thick, thick, DARK)
        merge(m, shown(own, lambda n: n[1] < -0.9))        # its foot is in the sea's bed
    if near(2):
        timber(m, p(-half - 0.1, -0.62), p(half + 0.1, -0.62), 0.46, 0.5, DARK)
    if braces and near(1):
        for s in of((-1, 1), (1,)):
            timber(m, p(s * (half + 0.25), SEA - 0.9), p(-s * (half - 0.1), -0.75), 0.24, 0.34, OAK)


def bollard(m, x, z, y=0.0, tall=1.25, r=0.42):
    """A mooring post: an oak trunk with an iron band under its head."""
    n = of(6, 5, 4, 4)
    bp.lathe(m, x, z, [(r, y - 0.1), (r * 0.92, y + tall - 0.12), (r * 0.7, y + tall)] if near(1) else [(r, y - 0.1), (r * 0.85, y + tall)], n, OAK, smooth=near(1))
    if near(0):
        own = bp.Mason()
        bp.lathe(own, x, z, [(r * 1.06, y + tall * 0.62), (r * 1.06, y + tall * 0.62 + 0.16)], n, IRON)
        merge(m, shown(own, lambda n: abs(n[1]) > 0.9))


def quay_wall(yard, outline, foot, top=0.0, batter=0.35, coping=0.32):
    """A block of coursed stone, its outline (x, z) seen from above, wider at the foot by `batter`,
    under a coping that stands out a little; its top is paved at `top`."""
    pts = np.array(outline, float)
    centre = pts.mean(0)

    def ring(y, out):
        d = pts - centre
        grown = pts + d / np.linalg.norm(d, axis=1)[:, None] * out
        return [(x, y, z) for x, z in grown]
    own = bp.Mason()
    if near(1):
        own.solid(STONE, [ring(foot, batter), ring(top - coping, 0.0)])
        own.solid(STONE, [ring(top - coping, 0.14), ring(top, 0.14)], shade=1.12)
    else:
        own.solid(STONE, [ring(foot, batter), ring(top, 0.05)])
    merge(yard.stone, shown(own, lambda n: n[1] < -0.9))   # its foot stands in the ground


def fender(m, x, z, out, foot, top):
    """An upright balk on a stone face that ships lie against; `out`: the face's unit vector (x, z)."""
    timber(m, (x + out[0] * 0.24, foot, z + out[1] * 0.24), (x + out[0] * 0.12, top, z + out[1] * 0.12), 0.4, 0.4, DARK)


def ladder(m, x, z, out, foot, top=0.35, wide=0.95):
    """A ladder of oak down a face to the water."""
    side = (out[1], -out[0])
    p = lambda u, y: (x + out[0] * 0.4 + side[0] * u, y, z + out[1] * 0.4 + side[1] * u)
    for s in (-1, 1):
        timber(m, p(s * wide / 2, foot), p(s * wide / 2, top), 0.16, 0.16, GOLD)
    n = int((top - foot) / 0.6)
    for i in range(n):
        timber(m, p(-wide / 2, foot + 0.35 + i * 0.6), p(wide / 2, foot + 0.35 + i * 0.6), 0.12, 0.12, GOLD)


def barrel(m, x, z, y=0.0, r=0.62, tall=1.7, surface=GOLD):
    n = of(8, 6, 5, 4)
    own, hoops = bp.Mason(), bp.Mason()
    bp.lathe(own, x, z, [(r * 0.78, y), (r, y + tall / 2), (r * 0.78, y + tall)], n, surface)
    if near(0):
        for f in (0.2, 0.72):
            bp.lathe(hoops, x, z, [(r * 0.96, y + tall * f), (r * 0.99, y + tall * (f + 0.08))], n, DARK)
    merge(m, shown(own, lambda n: n[1] < -0.9))
    merge(m, shown(hoops, lambda n: abs(n[1]) > 0.9))


def crate(m, x, z, y=0.0, size=(1.5, 1.2, 1.2), turn=0.0, surface=OAK):
    """A chest of boards in a frame, `turn` degrees about its middle."""
    own = bp.Mason()
    a, b, c = size
    block(own, -a / 2, a / 2, 0.0, b, -c / 2, c / 2, surface)
    if near(0):
        for s in (-1, 1):
            block(own, s * a * 0.36 - 0.09, s * a * 0.36 + 0.09, -0.01, b + 0.05, -c / 2 - 0.05, c / 2 + 0.05, DARK)
    merge(m, moved(shown(own, lambda n: n[1] < -0.9), turn, (x, y, z)))


def sacks(yard, places):
    """Sacks of undyed cloth, one at each (x, y, z, turn)."""
    rect, px, _ = hh.MERCHANTS["daub"]
    for i, (x, y, z, turn) in enumerate(places):
        own = bp.Mason()
        n = of(6, 5, 4, 4)
        ring = lambda u, r, h: [(u, h + r * 0.62 * math.sin(math.tau * k / n), r * math.cos(math.tau * k / n)) for k in range(n)]
        own.solid(OAK, [ring(-0.85, 0.22, 0.3), ring(-0.6, 0.5, 0.33), ring(0.55, 0.52, 0.33), ring(0.85, 0.24, 0.28)], smooth=True)
        o = hh.lay(moved(own, turn, (x, y, z)).out[OAK], bp.TILE_M[OAK], rect, px)
        shade = 1.0 + 0.2 * chance(i, 4.4)
        yard.rock(hh.dyed(o, (1.15 * shade, 1.02 * shade, 0.8 * shade)))


def coil(m, x, z, y=0.0, r=0.62):
    """A mooring rope, coiled down."""
    if near(0):
        own = bp.Mason()
        bp.lathe(own, x, z, [(r, y), (r * 0.9, y + 0.4), (r * 0.42, y + 0.42), (r * 0.4, y + 0.1)], 8, OAK)
        merge(m, shown(own, lambda n: n[1] < -0.9))


def beacon(m, x, z):
    """An iron fire basket on a post, for ships to steer by."""
    timber(m, (x, -0.1, z), (x, 6.2, z), 0.36, 0.36, DARK, taper=0.75)
    if near(2):
        bp.lathe(m, x, z, [(0.3, 6.1), (0.75, 7.3)], of(8, 6, 4), IRON, smooth=False)
        bp.lathe(m, x, z, [(0.55, 7.2), (0.3, 7.7)], of(7, 5, 4), GOLD, smooth=False)       # the billets in it
    if near(0):
        for dx, dz in ((1.2, 0), (-1.2, 0), (0, 1.2), (0, -1.2)):
            timber(m, (x + dx, 0.0, z + dz), (x, 1.7, z), 0.2, 0.24, DARK)


def treadwheel_crane(m, turn, at, jib=(9.0, 13.17), wheel_r=2.95):
    """A treadwheel crane that stands fast on a deck: a trestle on each side of one wheel, a jib of
    two legs from its front sill, stays from the trestles' heads, the rope from the drum over the
    jib's head down to a bale. Its middle at `at`, its jib towards +z turned by `turn` degrees;
    `jib`: how far out and how high its head stands."""
    own = bp.Mason()
    axle, side, head = 3.9, 1.75, 6.5
    for s in of((-1, 1), (-1, 1), (-1, 1), (0,)):          # from very far one trestle and one leg stand for two
        x = s * side
        for z in (-1, 1):
            timber(own, (x, 0.1, z * 2.5), (x, head, z * 0.3), 0.42, 0.46, DARK)
        if near(2):
            timber(own, (x, 0.2, -3.1), (x, 0.2, 3.3), 0.5, 0.4, DARK)
        if near(1):
            timber(own, (x, axle - 0.42, -1.5), (x, axle - 0.42, 1.5), 0.34, 0.4, DARK)       # the rail the axle turns in
    if near(2):
        timber(own, (-side - 0.4, head, 0.0), (side + 0.4, head, 0.0), 0.5, 0.46, DARK)
    for z in (-2.6, 2.9):
        if near(2):
            timber(own, (-side - 0.3, 0.2, z), (side + 0.3, 0.2, z), 0.46, 0.4, DARK)
    # the wheel
    sides, arms = of(13, 10, 8, 6), of(8, 6, 0, 0)
    x0, x1 = -0.75, 0.85
    wheel = bp.Mason()
    hoop(wheel, x0, x1, wheel_r - 0.34, wheel_r - 0.2, sides, OAK)
    if near(1):
        for a, b in ((x0, x0 + 0.2), (x1 - 0.2, x1)):
            hoop(wheel, a, b, wheel_r - 0.36, wheel_r, sides, OAK)
    for x in of((x0 + 0.1, x1 - 0.1), (x0 + 0.1, x1 - 0.1), (0.0,), (0.0,)):
        for i in range(arms // 2):
            a = math.tau * i / arms
            d = np.array((0.0, math.sin(a), math.cos(a))) * (wheel_r - 0.25)
            timber(wheel, np.array((x, 0.0, 0.0)) - d, np.array((x, 0.0, 0.0)) + d, 0.22, 0.2, OAK)
    if near(2):
        round_x(wheel, -side - 0.35, side + 0.35, 0.26, of(7, 6, 4), DARK)
    if near(1):
        round_x(wheel, x1 + 0.08, side - 0.3, 0.45, of(8, 6), DARK)                           # the drum
    merge(own, moved(wheel, 0.0, (0.0, axle, 0.0)))
    # the jib
    heel, tip = np.array((0.0, 0.5, 2.9)), np.array((0.0, jib[1] - 0.35, jib[0]))
    for s in of((-1, 1), (-1, 1), (-1, 1), (0,)):
        timber(own, heel + (s * 1.45, 0, 0), tip + (s * 0.3, 0, 0), 0.4, 0.48, OAK, taper=0.75)
        if near(2):
            timber(own, (s * side, head, 0.1), heel + (tip - heel) * 0.62 + (s * 0.75, 0, 0), 0.24, 0.28, DARK)      # the stay
    if near(1):
        for f in of((0.22, 0.48, 0.74), (0.4, 0.75)):
            at_ = heel + (tip - heel) * f
            w = 1.45 + (0.3 - 1.45) * f
            timber(own, at_ - (w, 0, 0), at_ + (w, 0, 0), 0.24, 0.22, OAK)
        round_x(own, -0.12, 0.12, 0.36, of(9, 6), IRON, tuple(tip + (0, -0.05, 0.1)))
        timber(own, (1.15, axle + 0.4, 0.2), tuple(tip + (0.0, 0.3, 0.0)), 0.1, 0.1, GOLD)
    hang = tip[2] + 0.44
    if near(2):
        timber(own, (0.0, tip[1], hang), (0.0, 3.2, hang), of(0.1, 0.12, 0.16), of(0.1, 0.12, 0.16), GOLD)
        timber(own, (0.0, 3.3, hang), (0.0, 2.7, hang), 0.3, 0.3, IRON)
        block(own, -0.7, 0.7, 1.35, 2.35, hang - 0.55, hang + 0.55, OAK)                      # the load, slung
    if near(0):
        for s in (-1, 1):
            timber(own, (0.0, 2.8, hang), (s * 0.7, 2.3, hang), 0.09, 0.09, GOLD)
            timber(own, (s * 0.45, 1.3, hang), (s * 0.45, 2.42, hang), 0.12, 1.2, DARK)
    merge(m, moved(own, turn, at))
