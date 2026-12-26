#!/usr/bin/env python3
"""What each stage of a pack's 3D build was made from, and whether that still holds.

Every stage writes the fingerprint of its inputs into <map3d_dir>/bake/
inputs.json when it ends: the scripts that made it, the tables' values, the
pack's own files and the earlier stages' output it read. Run bare, this
compares every built pack with the tree as it is and names each stage that has
to run again (exit 1); CI runs it.

  python3 tools/map3d/bake_inputs.py
  python3 tools/map3d/bake_inputs.py --stamp world [--map ID]

A fingerprint is of what a stage READS: a script's comments and docstrings, a
table's `notes` and a balance row no stage uses are left out, so rewording
them asks for no bake. A script change that is meant to move nothing still
does: run the stage, and it stamps itself; where its output comes out the same,
only inputs.json changes.
"""
import argparse
import ast
import csv
import hashlib
import io
import json
import os
import re
import subprocess
import sys
import tokenize

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
sys.path.insert(0, os.path.join(ROOT, "tools"))
from packs import default_pack, map3d_dir  # noqa: E402
import data_index  # noqa: E402

TABLES = "data/screens/map3d/"
WORLD = ["tools/map3d/%s.py" % n for n in ("bake_world", "landform", "bake_streets", "bake_castles", "bake_houses", "bake_quays", "bake_farmsteads", "bake_works", "bake_things", "bake_walls", "taken_ground")]
BIOMES = ["assets/maps/{map}/world_biome_weights_%d.png" % n for n in range(4)]
ROUTES = ["map_route_smoothing_steps", "map3d_road_width_m", "map3d_trail_width_m"]
# stage -> what it reads: files from the repository's root ({map}: the pack's
# id, {bake}: its bake folder; after a space, the pattern of the keys it
# reads in a key,value table) and the balance rows. The order is build_pack.sh's.
STAGES = {
    "world": {
        "files": WORLD + [TABLES + "map3d_bake.csv ^(?!relief_ao_)", TABLES + "map3d_fields.csv", TABLES + "map3d_houses.csv", TABLES + "map3d_places.csv", TABLES + "map3d_quarters.csv",
                          "data/maps/{map}/geography/cells.csv", "data/maps/{map}/geography/coasts.csv",
                          "data/maps/{map}/geography/rivers.csv", "data/maps/{map}/geography/routes.csv",
                          "data/maps/{map}/political/burgs.csv", "data/maps/{map}/political/provinces.csv", "assets/maps/{map}/world_relief.png",
                          "assets/maps/{map}/world_cell_index.png"] + BIOMES + ["{bake}/manor_land.csv"],
        "balance": ROUTES + ["elevation_sea_level", "elevation_m_per_unit", "map_river_taper_gamma",
                             "map3d_pier_deck_m"]},
    "march_grid": {
        "files": ["tools/map3d/bake_march_grid.py", "{bake}/height_war.r16", "{bake}/world.json"],
        "balance": ["army_march_grid_px", "army_march_slope_smooth_m", "army_march_slope_run_m",
                    "army_march_land_min_permille"]},
    "trees": {
        "files": ["tools/map3d/bake_trees.py", "tools/map3d/bake_things.py", "tools/map3d/taken_ground.py", TABLES + "map3d_trees.csv",
                  TABLES + "map3d_tree_species.csv", TABLES + "map3d_houses.csv",
                  "data/maps/{map}/geography/routes.csv"] + BIOMES + [
                      "{bake}/height_war.r16", "{bake}/world.json", "{bake}/fields.png", "{bake}/settled.png",
                      "{bake}/field_edges.png", "{bake}/hedge_lines.png", "{bake}/rivers.json", "{bake}/houses.csv"],
        "balance": ROUTES},
    "relief_ao": {
        "files": ["tools/map3d/bake_relief_ao.py", TABLES + "map3d_bake.csv ^relief_ao_", "{bake}/height_war.r16",
                  "{bake}/world.json"],
        "balance": []},
    # the committed terrain regions, from the raw grids bake_world.py leaves on
    # the machine: known by the copies of them that are committed
    "terrain": {"files": ["{bake}/height_war.r16", "{bake}/color_preview.png", "{bake}/world.json"], "balance": []},
}
RERUN = {"world": "python3 tools/map3d/bake_world.py, then every stage after it",
         "march_grid": "python3 tools/map3d/bake_march_grid.py", "trees": "python3 tools/map3d/bake_trees.py",
         "relief_ao": "python3 tools/map3d/bake_relief_ao.py",
         "terrain": "tools/map3d/build_world.gd, tools/map3d/bake_layers.gd, then --stamp terrain"}

def python_code(text):
    """A script's source without its comments, docstrings and blank lines."""
    lines = text.splitlines()
    for t in tokenize.generate_tokens(io.StringIO(text).readline):
        if t.type == tokenize.COMMENT:
            lines[t.start[0] - 1] = lines[t.start[0] - 1][:t.start[1]]
    for node in ast.walk(ast.parse(text)):
        if isinstance(node, (ast.Module, ast.FunctionDef, ast.ClassDef)) and ast.get_docstring(node) is not None:
            doc = node.body[0]
            for i in range(doc.lineno - 1, doc.end_lineno):
                lines[i] = ""
    return "\n".join(line.rstrip() for line in lines if line.strip())


def table_values(text):
    """A table's rows without its `notes`."""
    rows = list(csv.DictReader(io.StringIO(text)))
    return json.dumps([{k: v for k, v in r.items() if k not in ("notes", None)} for r in rows], sort_keys=True)


def fingerprint(path, keep=""):
    """The fingerprint of one file's content; `keep` (a pattern) takes only the
    rows of a key,value table whose key it matches."""
    if path.endswith((".py", ".csv")):
        with open(path, encoding="utf-8-sig", newline="") as f:
            text = f.read()
        if path.endswith(".py"):
            data = python_code(text)
        elif keep:
            data = json.dumps(sorted((r["key"], r["value"]) for r in csv.DictReader(io.StringIO(text))
                                     if re.match(keep, r["key"])))
        else:
            data = table_values(text)
        return hashlib.md5(data.encode("utf-8")).hexdigest()[:12]
    with open(path, "rb") as f:
        data = f.read()
    return hashlib.sha1(b"blob %d\0" % len(data) + data).hexdigest()[:12]   # git's own name for it


def committed(name):
    """The fingerprint of a picture or a grid this checkout leaves out (CI's
    does), as git names it; "missing" for a file git does not know either."""
    got = subprocess.run(["git", "ls-files", "-s", "--", name], cwd=ROOT, capture_output=True, text=True).stdout
    return got.split()[1][:12] if got and not name.endswith((".py", ".csv")) else "missing"


def files_of(stage, map_id):
    """(the file from the repository's root, the pattern of the keys read in it) for each file of a stage."""
    bake = os.path.relpath(os.path.join(map3d_dir(map_id), "bake"), ROOT)
    for name in STAGES[stage]["files"]:
        name, _, keep = name.replace("{map}", map_id).replace("{bake}", bake).partition(" ")
        yield name, keep


def inputs_of(stage, map_id):
    """{input: fingerprint} of a stage as the tree stands; "missing" for a file that is not there."""
    out = {}
    for name, keep in files_of(stage, map_id):
        path = os.path.join(ROOT, name)
        out[(name + " " + keep).strip()] = fingerprint(path, keep) if os.path.isfile(path) else committed(name)
    values = data_index.balance() if STAGES[stage]["balance"] else {}
    for key in STAGES[stage]["balance"]:
        out["balance " + key] = repr(values.get(key))
    return out


def built_packs():
    """The packs that have a 3D build."""
    with open(os.path.join(ROOT, "data", "world", "maps.csv"), encoding="utf-8") as f:
        return [r["map_id"] for r in csv.DictReader(f)
                if os.path.isfile(os.path.join(map3d_dir(r["map_id"]), "manifest.json"))]


def paths_read():
    """Every file, from the repository's root, whose change can make this check
    fail (or pass again): CI runs it when one of them changes."""
    out = {"data/tables.csv", "data/world/maps.csv"}
    balance_paths = data_index.balance_paths()
    for map_id in built_packs():
        out.add(os.path.relpath(record_path(map_id), ROOT))
        for stage in STAGES:
            out.update(name for name, _keep in files_of(stage, map_id))
            out.update(os.path.relpath(balance_paths[key], ROOT) for key in STAGES[stage]["balance"])
    return out


def record_path(map_id):
    return os.path.join(map3d_dir(map_id), "bake", "inputs.json")


def read_record(map_id):
    path = record_path(map_id)
    if not os.path.isfile(path):
        return {}
    with open(path) as f:
        return json.load(f)


def stamp(stage, map_id):
    """Record what `stage` has just been made from."""
    record = read_record(map_id)
    record[stage] = inputs_of(stage, map_id)
    with open(record_path(map_id), "w") as f:
        json.dump(record, f, indent=1, sort_keys=True)
        f.write("\n")


def stale(record, now):
    """The inputs that differ between what a stage was made from and `now`."""
    return sorted(k for k in set(record) | set(now) if record.get(k) != now.get(k))


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("--stamp", choices=sorted(STAGES))
    ap.add_argument("--map", default="")
    args = ap.parse_args(argv)
    if args.stamp:
        stamp(args.stamp, args.map or default_pack())
        return 0
    built = built_packs()
    bad = 0
    for map_id in built:
        record = read_record(map_id)
        for stage in STAGES:
            changed = stale(record.get(stage, {}), inputs_of(stage, map_id))
            if changed:
                bad += 1
                print("bake_inputs: %s's %s was made from other inputs: %s\n  run %s"
                      % (map_id, stage, ", ".join(changed), RERUN[stage]))
    if not bad:
        print("bake_inputs: %s — every stage is up to date" % (", ".join(built) or "no built pack"))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
