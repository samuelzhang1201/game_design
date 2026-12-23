#!/usr/bin/env python3
"""The poor people's houses of the 3D map, built by hand: three cottages and the byre.

  python3 tools/map3d/cottages/build_cottages.py [name ...]
  python3 tools/map3d/cottages/build_cottages.py --out <folder> [name ...]

They are the commonest buildings of the country: small, of rough stone or a low frame, low under
the roof. Each fills the box its row in data/screens/map3d/map3d_houses.csv claims (width, depth,
height), which is read from there, so the map's layout stays as it is:

  * cottage_a: one room of rubble stone under tiles, a stone chimney outside one gable;
  * cottage_b: stone to the eave, both gables boarded above the tie beam, a loft hatch under a
    hoist beam in one of them, a chimney through the ridge;
  * cottage_c: gable to the street, a low oak frame with daub on a stone sill wall, tiles;
  * byre: rubble walls behind and at both ends, two thirds of the front open on oak posts, with a
    manger, a rack and straw inside and the roof's timbers seen from below; the last third closed.

Each file holds its house four times, each time with less on it: the four levels of detail
(palaces/hand_house.py). Three kinds of surface, bound in scenes/models/buildings/<name>.tscn: the
cottages on the farms' atlas, the byre on the barns' (assets/3D/buildings/town_kit/), whose shared
strip gives the roof, the stone, the daub, the oak, the boards and, as its palest oak, the straw;
the glass is the town's, each window's vertex colour its own number.
"""
import csv
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(os.path.dirname(HERE), "palaces"))
import build_palaces as bp  # noqa: E402
import hand_house as hh  # noqa: E402
from build_palaces import Face  # noqa: E402
from hand_house import CAP, LIFT, TIMBER, Kit, block, body, door, framed, gable_frame, light, near, roof, shutters, stack, timber  # noqa: E402

FOOT = -18.0                  # the bottom of the walls, as under every house


def box(name):
    """The box the house's row claims: (wide, deep, high)."""
    with open(bp.ROWS, encoding="utf-8") as f:
        row = next(r for r in csv.DictReader(f) if r["type"] == name)
    return tuple(float(row[k]) for k in ("width_m", "depth_m", "height_m"))


def cottage_a(k):
    """One room of rubble stone, its chimney outside the right gable."""
    wide, deep, high = box("cottage_a")
    over, verge = 0.7, 0.5
    hx, hz = wide / 2 - verge, deep / 2 - over
    eave, apex = 5.4, high - 1.6 - LIFT - CAP
    end = Face(hx, 0.0, "+x")
    body(k.rock, end, hz, 2 * hx, FOOT, eave, apex)
    roof(k, end, hz, 2 * hx, eave, apex, over, verge)
    stack(k, hx - 0.4, hx + verge - 0.15, -0.95, 0.95, FOOT, high)
    if near(1):                                                       # the hearth's breast, as far up as the eave
        end.box(k.rock, -1.6, 1.6, FOOT, eave - 0.3, -0.1, 0.34, "stone", head=0.3)
    front, back = Face(0.0, hz, "+z"), Face(0.0, -hz, "-z")
    door(k, front, -1.6, 1.7, 3.4)
    light(k.oak, front, 3.9, 2.3, 1.3, 1.4)
    shutters(k, front, 3.9, 2.3, 1.3, 1.4)
    light(k.oak, back, 3.2, 2.3, 1.1, 1.3)
    if near(0):                                                       # a stone bench beside the door
        front.box(k.rock, 0.3, 2.5, -0.4, 0.85, -0.1, 0.5, "stone")


def cottage_b(k):
    """Stone to the eave, the gables boarded above it, a loft hatch in the right one."""
    wide, deep, high = box("cottage_b")
    over, verge = 0.7, 0.5
    hx, hz = wide / 2 - verge, deep / 2 - over
    eave, apex = 5.8, high - 1.5 - LIFT - CAP
    end, other = Face(hx, 0.0, "+x"), Face(-hx, 0.0, "-x")
    body(k.rock, end, hz, 2 * hx, FOOT, eave, apex)
    roof(k, end, hz, 2 * hx, eave, apex, over, verge)
    stack(k, -4.9, -3.5, -0.7, 0.7, apex - 2.0, high)
    for e in (end, other):
        k.boards.solid(TIMBER, [[e.p(a, b, o) for a, b in ((-hz, eave), (hz, eave), (0.0, apex))] for o in (-0.05, 0.14)])
        if near(2):
            e.box(k.oak, -hz, hz, eave - 0.3, eave + 0.26, -0.1, 0.26, TIMBER)                  # the tie beam the boards stand on
    end.box(k.pale, -0.75, 0.75, eave + 1.0, eave + 3.2, 0.0, 0.24, TIMBER)                     # the loft's hatch
    if near(1):
        for s in (-1, 1):
            end.box(k.oak, s * 0.92 - 0.17, s * 0.92 + 0.17, eave + 0.26, eave + 3.4, 0.0, 0.3, TIMBER)
        end.box(k.oak, -1.3, 1.3, eave + 3.2, eave + 3.52, 0.0, 0.3, TIMBER)
        timber(k.oak, end.p(0.0, eave + 4.0, -0.4), end.p(0.0, eave + 4.0, verge - 0.03), 0.3, 0.3)   # the hoist's beam
    front, back = Face(0.0, hz, "+z"), Face(0.0, -hz, "-z")
    door(k, front, 2.2, 1.7, 3.4)
    light(k.oak, front, -3.6, 2.4, 1.3, 1.4)
    shutters(k, front, -3.6, 2.4, 1.3, 1.4)
    light(k.oak, back, -2.8, 2.4, 1.1, 1.3)
    if near(1):                                                       # a low stone foot along the front, where the wall is thickest
        front.box(k.rock, -hx, 1.0, -0.4, 0.9, -0.1, 0.3, "stone", head=0.25)


def cottage_c(k):
    """Gable to the street: a low oak frame with daub on a stone sill wall."""
    wide, deep, high = box("cottage_c")
    over, verge, sill = 0.7, 0.5, 1.1
    half, hz = wide / 2 - over, deep / 2 - verge
    eave, apex = 5.6, high - 1.3 - LIFT - CAP
    front, back = Face(0.0, hz, "+z"), Face(0.0, -hz, "-z")
    block(k.rock, -half - 0.12, half + 0.12, FOOT, sill, -hz - 0.12, hz + 0.12, "stone")
    body(k.daub, front, half, 2 * hz, sill, eave, apex)
    roof(k, front, half, 2 * hz, eave, apex, over, verge, tails=False)
    stack(k, -0.75, 0.75, -hz + 1.2, -hz + 2.6, apex - 2.6, high)
    framed(k, front, half, sill, eave, gaps=((-2.2, 0.85), (2.9, 0.75)), rail=False)
    framed(k, back, half, sill, eave)
    framed(k, Face(half, 0.0, "+x"), hz, sill, eave, gaps=((1.6, 0.7),))
    framed(k, Face(-half, 0.0, "-x"), hz, sill, eave)
    for e in (front, back):
        gable_frame(k, e, half, eave, apex)
    door(k, front, -2.2, 1.7, 3.3)
    light(k.oak, front, 2.9, 2.5, 1.2, 1.4)
    light(k.oak, Face(half, 0.0, "+x"), 1.6, 2.5, 1.1, 1.3)


def stall(k, hx, hz, wall, part, floor, eave):
    """What stands in the byre's open part: the manger along the back wall with hay in it, the
    rack over it, the litter and a heap of straw."""
    z0, x0, x1 = -hz + wall, -hx + wall + 0.3, part - 0.4
    if not near(2):
        return
    block(k.pale, x0, x1, 0.95, 1.55, z0, z0 + 0.95)
    block(k.straw, x0 - 0.1, x1 + 0.1, floor, floor + 0.16, z0 + 1.3, hz - 1.5)
    if near(1):
        block(k.straw, x0 + 0.1, x1 - 0.1, 1.5, 1.7, z0 + 0.08, z0 + 0.87)
        bp.pyramid(k.straw, -hx + wall + 1.5, hz - 2.9, 1.4, floor, 1.7, TIMBER)
    if near(0):
        for i in range(4):
            x = x0 + 0.12 + i * (x1 - x0 - 0.24) / 3
            block(k.pale, x - 0.1, x + 0.1, floor, 0.95, z0 + 0.7, z0 + 0.9)
        timber(k.oak, (x0, 3.0, z0 + 0.8), (x1, 3.0, z0 + 0.8), 0.12, 0.12)
        for i in range(8):
            x = x0 + 0.5 + i * (x1 - x0 - 1.0) / 7
            timber(k.oak, (x, 1.75, z0 + 0.2), (x, 3.0, z0 + 0.8), 0.07, 0.07)


def byre(k):
    """Long and low, two thirds of its front open on oak posts; one looks into it."""
    wide, deep, high = box("byre")
    over, verge, wall, floor, eave = 0.6, 0.4, 0.8, 0.12, 4.4
    hx, hz, apex = wide / 2 - verge, deep / 2 - over, high - LIFT - CAP
    part = 2.4                                                        # where the closed third begins
    end, front = Face(hx, 0.0, "+x"), Face(0.0, hz, "+z")
    block(k.rock, -hx, hx, FOOT, floor, -hz, hz, "stone")                                       # the footing: its top is the floor
    block(k.rock, -hx + wall, hx - wall, floor, eave, -hz, -hz + wall, "stone")
    gable = [(-hz, floor), (hz, floor), (hz, eave), (0.0, apex), (-hz, eave)]
    for e in (end, Face(-hx, 0.0, "-x"), Face(part + wall, 0.0, "+x")):
        k.rock.solid("stone", [[e.p(a, b, o) for a, b in gable] for o in (-wall, 0.0)])
    block(k.rock, part + wall, hx - wall, floor, eave, hz - wall, hz, "stone")
    roof(k, end, hz, 2 * hx, eave, apex, over, verge)
    if near(2):
        front.box(k.oak, -hx + wall, part, eave - 0.45, eave, -0.45, 0.0, TIMBER)               # the plate over the open bays
    bay = (part + hx - wall) / 3
    for x in (-hx + wall + bay, -hx + wall + 2 * bay):
        front.box(k.oak, x - 0.22, x + 0.22, floor, eave - 0.45, -0.45, -0.01, TIMBER)
        if near(1):
            front.box(k.rock, x - 0.36, x + 0.36, floor, floor + 0.34, -0.6, 0.0, "stone")
            timber(k.oak, (x, eave - 0.2, -hz + wall), (x, eave - 0.2, hz - 0.4), 0.3, 0.34)    # the tie beam behind the post
        if near(0):
            for s in (-1, 1):
                timber(k.oak, front.p(x + s * 0.2, eave - 1.5, -0.22), front.p(x + s * 1.2, eave - 0.5, -0.22), 0.16, 0.22)
                timber(k.oak, (x, eave, s * (hz - 0.4)), (x, apex - 0.15, 0.0), 0.2, 0.26)       # a pair of rafters, seen from below
    stall(k, hx, hz, wall, part, floor, eave)
    if near(2):
        door(k, front, part + wall + 1.5, 1.6, 3.1, floor, split=1.6)
    light(k.oak, front, hx - wall - 1.2, 2.3, 0.9, 0.9)


HOUSES = {"cottage_a": (cottage_a, "tile"), "cottage_b": (cottage_b, "tile"), "cottage_c": (cottage_c, "tile"), "byre": (byre, "slate")}


def built(name):
    """The house at each of its levels."""
    make, roofing = HOUSES[name]

    def at(_level):
        k = Kit()
        make(k)
        return k.laid(roofing)
    return hh.levels(at)


def main():
    names = sys.argv[1:]
    out = names[1] if names[:1] == ["--out"] else None
    for name in names[2 if out else 0:] or HOUSES:
        hh.write(name, "tools/map3d/cottages", built(name), os.path.join(out, name + ".glb") if out else None)


if __name__ == "__main__":
    main()
