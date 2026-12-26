#!/usr/bin/env python3
"""The wall an open settlement would have, in the rows of houses.csv: bake/town_walls.csv.

The crown can wall a town while the game runs (GameState.town_walls), and the map then draws the rows of
that town from here beside its own. lay() plans a line for every settlement without walls or a citadel,
whoever holds it, by the one planner of walls (bake_houses.fortify) and a street town's own numbers
(bake_streets.wall_rules). It is asked last, when the whole country stands, and moves nothing that does: the
line goes round the houses and what furnishes them (bake_things.py), a gate stands on each main street
as on each road, and where a pier stands in the line the quay's own rule cuts it (bake_houses.clear_under).
The fields are left as they are, as they are round the walls houses.csv has. Pure, in world metres.
"""
import bake_houses
import bake_streets
import bake_works
from bake_houses import ROAD

KINDS = ("wall", "wall_gate", "wall_tower")
WORKS = {"walls", "citadel"}                   # burgs.csv `features` of a settlement that is not open
STANDS = ("house", "barn", "landmark")         # the roles the line goes round
COLUMNS = ["burg_code", "rank", "x_m", "z_m", "yaw_deg", "type", "scale", "height_scale", "stretch"]


def is_open(burg):
    return not WORKS & set(str(burg.get("features") or "").split("|"))


def lay(burgs, settled, things, streets, rules, types, country, k):
    """town_walls.csv's rows. `burgs`: [(burgs.csv's row, x, z)]; `settled` and `things`: {code: its rows};
    `streets`: streets.csv's rows; `k`: the bake's vertices to a pack pixel. The main streets are taken as
    roads in the country's ground, so nothing may be laid by it afterwards."""
    ways = bake_works.by_code(streets)
    out = []
    for burg, x, z in burgs:
        if is_open(burg):
            code = burg["burg_code"]
            out += line(burg, x, z, settled.get(code, []) + things.get(code, []), ways.get(code, []), rules, types, country, k)
    return out


def line(burg, x, z, own, ways, rules, types, country, k):
    """The wall of one settlement at (x, z) round its rows `own`; [] for too few houses to ring."""
    def here(rows):
        return [dict(r, x_m=float(r["x_m"]) - x, z_m=float(r["z_m"]) - z) for r in rows]
    rows = here(r for r in own if types[r["type"]]["role"] in STANDS)
    if not rows:
        return []
    ground = country.ground.at(x, z)
    within = []
    for s in ways:
        points = [tuple(float(v) for v in p.split()) for p in s["points"].split("|")]
        rank, half = int(s["rank"]), float(s["half_m"])
        if rank == 0:
            ground.add_line(ROAD, points, half)
        elif rank <= bake_works.LANE:
            within += [(px, pz, half + rules["wall_clear_m"]) for px, pz in points]
    vh, vw = country.height.shape
    wall = bake_houses.fortify(dict(burg, features="walls"), rows, bake_streets.wall_rules(rules), types, country.land, k, vw, vh,
                               ground, height=country.height, centre=bake_streets.middle_of(rows), within=within)
    piers = here(r for r in own if types[r["type"]]["role"] == "pier")
    first = max(int(r["rank"]) for r in own) + 1
    kept = [r for r in bake_houses.clear_under(wall, piers, types, rules) if r["type"] in KINDS]
    return [dict(r, rank=first + i, x_m=round(r["x_m"] + x, 2), z_m=round(r["z_m"] + z, 2)) for i, r in enumerate(kept)]
