#!/usr/bin/env python3
"""Builds the minster of the 3D map by hand, with the churches' pieces (build_churches.py).

  python3 tools/map3d/churches/build_minster.py [--out folder]

The one church a whole region knows, a tier above the city's: two towers under spires at its
front, between them a west front with a deep portal and a great window set into its wall, a high
nave of six bays held by flying buttresses over its aisles, transepts near its far end whose
roof meets the nave's at one height under a ridge turret, a short square-ended choir. Its plan
follows the model Tripo made of the reference picture
(assets/3D/model_wip/tripo_inbox/buildings/minster/, a local work folder); its turrets are towers
here, so that its outline stands over the city church's one spire. In metres, twice life size,
the front towards +z, as the churches are, on their surfaces (assets/3D/buildings/church_kit/); it
is fitted to its row in data/screens/map3d/map3d_houses.csv, and `--out` writes it to another
folder and leaves the game's files alone.
"""
import csv
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)
import build_churches as bc  # noqa: E402
from build_churches import DARK, DEEP, FOOT, Face, Hole, bp, hh, near, of  # noqa: E402

NAME = "minster"
W, AISLE = 11.0, 21.0                         # half the nave; the aisles' outer walls
LOW, LEAN, EAVE, RIDGE = 16.0, 25.0, 40.0, 56.0
CROSS, NAVE_END, FRONT = (-40.0, -22.0), 40.0, 50.0        # the transepts; where the towers begin; the front gable
CHOIR = -58.0                                 # the choir's square end
REACH = 30.0                                  # how far the transepts reach from the middle
TOWER_X, TOWER_Z, TOWER_H, TOWER_TOP, TIP = 16.5, 46.0, 6.0, 76.0, 110.0
WEST, ORDERS = 2.8, 6                         # how deep the door and the great window lie in the west front; the door's orders
STAGES = (18.0, 40.0, 58.0)                   # where the towers' stages end under the belfry
BUTTRESS = 1.9                                # how far the towers' buttresses reach out
LEDGES = tuple(y + 0.2 for y in STAGES[:2])   # their string courses, which run on across the west front
TURRET, TURRET_TIP = 2.2, 82.0                # the ridge turret over the crossing: half its width, its spire's point


def nave(m):
    """The nave and its aisles, and the stretch of it that runs on between the towers to the front."""
    wide = lambda u: Hole(u, 4.6, 9.6, 2.2, lights=2)
    clear = lambda u: Hole(u, 27.8, 33.2, 1.9, lights=2)
    bc.basilica(m, 0.0, CROSS[1], NAVE_END, W, AISLE, LOW, LEAN, EAVE, RIDGE, 6, "slate", wide, clear, 2.6, 7.5, fly=True)
    bc.hall(m, -W, W, NAVE_END - 0.5, FRONT, EAVE, RIDGE, "z", (0, 0, 0, WEST / DEEP))
    front = Face(0.0, FRONT, "+z")                                    # the west front: a wall WEST thick, its openings at its back
    door = Hole(0.0, 0.5, 6.4, 2.6, "door", splay=3.3)
    bc.gable(m, front, W, EAVE, RIDGE, [(17.0, [door]), (41.0, [Hole(0.0, 19.0, 27.8, 5.6, lights=6, splay=1.5)]),
        (None, [Hole(0.0, 48.0, None, 1.9)])], deep=WEST, lip=True)
    bc.portal(m, front, 0.0, door.half, door.spring, WEST, ORDERS)    # six orders, each back behind the last
    bc.door_steps(m, front, 0.0, 5.6, 2.0)
    edge = door.half + door.splay                                     # where the wall's face ends at the door
    inner = TOWER_X - TOWER_H                                         # the towers' faces: the wall and its mouldings run into their buttresses
    for s in (-1, 1):                                                 # the plinth: from the tower into the door, a base under each order
        bc.plinth(m, front, *sorted((s * inner, s * edge)))           # it ends inside the outermost base
        count = of(ORDERS, 1, 0, 0) if near(1) else 0
        for k in range(count):
            t = (k + 0.5) / count
            at, o = door.half + ORDERS * 0.5 * t, -WEST * (1 - t)
            front.box(m, *sorted((s * (at - 0.08), s * (at + 0.56))), FOOT, 2.6, o - 0.5, o + 0.6, head=0.3, shade=0.95)
    for y in LEDGES:                                                  # the towers' string courses, on across the wall between them
        bc.course(m, front, -inner, inner, y, 0.35)
    bc.cross(m, front, RIDGE + 0.6, RIDGE + 4.4, -0.4)


def towers(m):
    """The two towers at the front, each over its aisle's end: three stages, a belfry, a spire."""
    for s, out in ((-1, "-x"), (1, "+x")):
        x = s * TOWER_X
        stages = [
            (STAGES[0], {k: [Hole(0.0, 5.0, 11.4, 1.6, lights=2, lamp=DARK)] for k in ("+z", out)}, False),
            (STAGES[1], {k: [Hole(0.0, 24.0, 32.6, 1.5, lights=2, lamp=DARK)] for k in ("+z", out)}, False),
            (STAGES[2], {k: [Hole(u, 45.4, 52.4, 0.85, splay=0.4, lamp=DARK) for u in (-2.3, 2.3)] for k in ("+z", out)}, False),
            (TOWER_TOP, {k: [Hole(u, 61.6, 71.2, 1.35, "louvre", splay=0.45) for u in (-2.5, 2.5)] for k in ("+x", "-x", "+z", "-z")}, True)]
        faces = bc.square_tower(m, x, TOWER_Z, TOWER_H, stages, TOWER_TOP, deep=1.4, reach=BUTTRESS, feet=("+z", out), half=1.15, steps=4, high=54.0)
        clasp = (TOWER_H + FRONT - TOWER_Z + 0.4) / 2                 # a buttress in the angle of tower and west front: the wall's
        bc.buttress(m, faces["+x" if s < 0 else "-x"], s * clasp, clasp - (FRONT - TOWER_Z), 54.0, BUTTRESS, steps=4)   # mouldings end on it
        for side, f in faces.items():
            if side in ("+z", out):
                bc.plinth(m, f, -TOWER_H, TOWER_H)
            bc.eaves(m, f, -TOWER_H - 0.5, TOWER_H + 0.5, TOWER_TOP, 0.6, 0.0)
            if near(1):                                               # the parapet
                f.box(m, -TOWER_H - 0.6, TOWER_H + 0.6, TOWER_TOP, TOWER_TOP + 1.5, -0.1, 0.6)
        for sx in (-1, 1):
            for sz in (-1, 1):
                bc.spike(m, x + sx * (TOWER_H - 0.9), TOWER_Z + sz * (TOWER_H - 0.9), 1.25, TOWER_TOP - 0.5, TOWER_TOP + 13.0)
        bc.spire(m, x, TOWER_Z, 4.9, TOWER_TOP + 0.1, TIP)
        bc.finial(m, x, TOWER_Z, TIP - 0.3, TIP + 3.0)


def transepts(m):
    """The transepts: a gable with a great window and a door at each end. Over the crossing the
    nave's roof runs on through theirs, both ridges at one height, and a turret stands where they meet."""
    t0, t1 = CROSS
    tw, tz = (t1 - t0) / 2, (t0 + t1) / 2
    bc.hall(m, -REACH, REACH, t0, t1, EAVE, RIDGE, "x")
    bc.saddle(m, Face(0.0, t1, "+z"), t1 - t0, W, EAVE, RIDGE, "slate", ends=0.0)
    m.solid("slate", [[(a, y, b) for a, b in bc.polygon(0.0, tz, q)] for q, y in ((TURRET * 1.25, RIDGE - 3.0), (TURRET, RIDGE + 3.0), (TURRET, RIDGE + 9.0))])
    if near(1):
        m.solid("stone", [[(a, y, b) for a, b in bc.polygon(0.0, tz, TURRET + 0.25)] for y in (RIDGE + 8.6, RIDGE + 9.1)], shade=1.05)
    bc.spire(m, 0.0, tz, TURRET, RIDGE + 9.1, TURRET_TIP)
    bc.finial(m, 0.0, tz, TURRET_TIP - 0.2, TURRET_TIP + 2.4)
    for s, out in ((-1, "-x"), (1, "+x")):
        f = Face(s * REACH, tz, out)
        bc.gable(m, f, tw, EAVE, RIDGE, [(13.0, [Hole(0.0, 0.5, 4.8, 1.7, "door", splay=1.0)]), (41.0, [Hole(0.0, 16.0, 28.0, 4.4, lights=4, splay=0.7)]),
            (None, [Hole(0.0, 46.0, None, 1.6)])], lip=True)
        bc.portal(m, f, 0.0, 1.7, 4.8, DEEP, 2)
        bc.door_steps(m, f, 0.0, 2.8, 1.4)
        bc.course(m, f, -tw, tw, 13.4)
        for u0, u1 in ((-tw, -3.2), (3.2, tw)):
            bc.plinth(m, f, u0, u1)
        for q in (-1, 1):
            bc.buttress(m, f, q * (tw - 1.0), 1.05, 35.0, 1.9)
            p = f.p(q * (tw - 0.6), 0.0, -0.9)
            bc.spike(m, p[0], p[2], 1.05, EAVE - 2.0, EAVE + 10.0)
        bc.cross(m, f, RIDGE + 0.6, RIDGE + 4.0, -0.4)
        for z, side in ((t1, "+z"), (t0, "-z")):                      # its two long walls, clear of the aisles
            h = (REACH - AISLE) / 2
            g = Face(s * (AISLE + REACH) / 2, z, side)
            bc.pierced(m, g, -h, h, FOOT, EAVE, [Hole(0.0, 20.0, 29.0, 1.4, lights=2)])
            bc.plinth(m, g, -h, h)
            up = Face(s * (W + AISLE) / 2, z, side)
            bc.pierced(m, up, -(AISLE - W) / 2, (AISLE - W) / 2, LOW, EAVE, [Hole(0.0, 27.8, 33.2, 1.6, lights=2)])
            bc.eaves(m, Face(s * (W + REACH) / 2, z, side), -(REACH - W) / 2, (REACH - W) / 2 - 0.3, EAVE)


def choir(m):
    """The choir past the transepts: two bays with their aisles, a square end with three tall lights."""
    wide = lambda u: Hole(u, 4.6, 9.6, 2.0, lights=2)
    clear = lambda u: Hole(u, 27.8, 33.2, 1.7, lights=2)
    bc.basilica(m, 0.0, CHOIR, CROSS[0], W, AISLE, LOW, LEAN, EAVE, RIDGE, 2, "slate", wide, clear, 2.4, 7.0, fly=True)
    back = Face(0.0, CHOIR, "-z")
    bc.gable(m, back, W, EAVE, RIDGE, [(41.0, [Hole(u, 12.0, 30.0 if u == 0.0 else 26.0, 1.9, lights=2, splay=0.6) for u in (-5.6, 0.0, 5.6)]), (None, [Hole(0.0, 46.0, None, 1.6)])], lip=True)
    bc.plinth(m, back, -W, W)
    bc.cross(m, back, RIDGE + 0.6, RIDGE + 4.0, -0.4)
    for s in (-1, 1):
        line = sorted([(s * W, LEAN), (s * AISLE, LOW)])
        bc.pierced(m, back, line[0][0], line[1][0], FOOT, line, [Hole(s * 16.0, 4.8, 9.6, 1.5, lights=2)])
        bc.coping(m, back, line, lip=True)
        bc.plinth(m, back, line[0][0], line[1][0])
        bc.buttress(m, back, s * (W + 0.2), 1.0, 36.0, 2.2)
        bc.buttress(m, back, s * (AISLE - 0.9), 0.9, LOW - 0.4, 2.0)


def minster(m):
    nave(m)
    towers(m)
    transepts(m)
    choir(m)


def main():
    args = sys.argv[1:]
    out = args[args.index("--out") + 1] if "--out" in args else None
    with open(bp.ROWS, encoding="utf-8") as f:
        rows = {row["type"]: row for row in csv.DictReader(f)}
    levels = hh.levels(bc.built(minster))
    if NAME in rows:
        levels = bc.fitted(levels, rows[NAME])
    hh.write(NAME, "tools/map3d/churches", levels, out and os.path.join(out, NAME + ".glb"))


if __name__ == "__main__":
    main()
