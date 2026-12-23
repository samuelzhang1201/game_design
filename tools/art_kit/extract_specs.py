"""Write the cc_art_check add-on's specs.json from what the game ships today.

    python3 tools/art_kit/extract_specs.py          # needs the bpy module (pip install bpy)
    blender -b --factory-startup --python tools/art_kit/extract_specs.py
    python3 tools/art_kit/extract_specs.py --houses # the houses alone, the units kept as they are; no bpy

The artist's Blender add-on (tools/art_kit/blender/cc_art_check/) checks a
model against the game's contract without reading the repository, so every
number it needs is copied here from the repository's own sources:

* houses — data/screens/map3d/map3d_houses.csv (type, role, footprint, roof kind) and the
  triangle ceiling of each house group (the acceptance standard's);
* units  — each shipped assets/3D/units/<code>/<code>.glb: its skeleton (bone
  names, rest head / tail / roll / parent, so the add-on can lay the same
  skeleton out as a template), its clips, its triangles and its rest height;
* names  — the node and image names of each shipped .glb (glb_names.py), which
  the game's model scene depends on: the add-on's export writes them and
  checks the file it wrote, so a new delivery overwrites the .glb as it is.

Rerun it after a house row or a unit's skeleton changes, then
tools/art_kit/build_kit.py to rebuild the zip.
"""
import csv
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb_names  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILDINGS = os.path.join(ROOT, "assets", "3D", "buildings")
OUT = os.path.join(ROOT, "tools", "art_kit", "blender", "cc_art_check", "specs.json")

# Triangle ceilings and picture sizes per house type: section 2 of
# docs/art_team/建筑模型验收标准.md (test_specs.py holds the two together).
# The footing the export adds is counted in.
HOUSE_BUDGET = {
    "byre": 3000,
    "cottage_a": 5000, "cottage_b": 5000, "cottage_c": 5000, "longhouse": 5000,
    "workshop": 5000, "barn": 5000,
    "townhouse_a": 8000, "townhouse_b": 8000, "townhouse_c": 8000,
    "chapel": 10000,
    "church": 25000, "church_b": 25000, "church_tower": 25000,
    "palace": 63000, "palace_b": 63000, "palace_c": 63000,
    "pier": 12000, "pier_cliff": 12000, "pier_stair": 12000,
}
HOUSE_ATLAS = {"byre": 1024}
# a type the standard does not list: a ship, or a stretch of the wall the game builds itself
OTHER_BUDGET, OTHER_ATLAS = 2200, 1024
HD = {"palace", "palace_b", "palace_c"}   # three materials and a normal map
FOOTING_M = 18.0     # tools/map3d/blender_houses/kit.py FOOT_M
HOLE_MAX_M = 1.0     # tests/map3d/test_map3d_houses_meshes.gd HOLE_MAX_M

# Units: which clips each needs, its ceiling, what its walk bones are called.
UNITS = {
    "infantry": {"label": "步兵", "clips": ["MARCH", "STANDBY", "GARRISON"], "optional": ["ATTACK"],
                 "loops": ["MARCH", "STANDBY", "GARRISON"], "weapon": "spear", "tris": 20000},
    "cavalry": {"label": "骑兵", "clips": ["MARCH", "STANDBY", "GARRISON", "ATTACK", "PIVOT_LEFT", "PIVOT_RIGHT"], "optional": ["DEFEND"],
                "loops": ["MARCH", "STANDBY", "GARRISON"], "weapon": "lance", "tris": 20000},
    "courier": {"label": "信使", "clips": ["GALLOP", "IDLE"], "optional": [],
                "loops": ["GALLOP", "IDLE"], "weapon": "", "tris": 20000},
}


def houses():
    out = {}
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv"), newline="") as f:
        for r in csv.DictReader(f):
            t = r["type"]
            roof = "hh_slate_" if "slate" in r["roof"] or t in HD else "hh_roof_"
            mats = (["hh_slate_" + t, "hh_stone_" + t, "hh_stone_" + t + "_foot"] if t in HD
                    else [roof + t, "hh_wall_" + t])
            out[t] = {"role": r["role"], "footprint_m": float(r["footprint_m"]),
                      "width_m": float(r["width_m"]), "depth_m": float(r["depth_m"]),
                      "height_m": float(r["height_m"]), "notes": r["notes"],
                      "tris": HOUSE_BUDGET.get(t, OTHER_BUDGET),
                      "atlas_px": HOUSE_ATLAS.get(t, 2048 if t in HOUSE_BUDGET else OTHER_ATLAS),
                      "materials": mats, "hd": t in HD}
            out[t].update(house_names(t))
    return out


def house_names(t):
    """The mesh node and image names of the shipped house; a type with no
    model yet gets the names every house has (<type>_export, <type>_atlas)."""
    path = os.path.join(BUILDINGS, t, t + ".glb")
    if not os.path.exists(path):
        return {"object": t + "_export", "images": [t + "_atlas"]}
    n = glb_names.read(path)
    return {"object": n["meshes"][0], "images": n["images"]}


def unit_names(code):
    """The rig and mesh node names of the shipped regiment, and its three
    images by role (<x>_n the normal map, <x>_mr metallic / roughness)."""
    n = glb_names.read(os.path.join(ROOT, "assets", "3D", "units", code, code + ".glb"))
    imgs = n["images"]
    role = lambda suffix: next((i for i in imgs if i.endswith(suffix)), "")
    base = next((i for i in imgs if not i.endswith(("_n", "_mr"))), "")
    return {"rig": n["roots"][0], "mesh": n["meshes"][0],
            "images": {"base": base, "normal": role("_n"), "mr": role("_mr")}}


def unit(code, spec):
    import bpy      # here, so that --houses runs without it
    path = os.path.join(ROOT, "assets", "3D", "units", code, code + ".glb")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=path)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    meshes = [o for o in bpy.data.objects if o.type == "MESH"]
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    mw = arm.matrix_world
    bones = []
    for b in arm.data.edit_bones:
        h, t = mw @ b.head, mw @ b.tail
        bones.append({"name": b.name, "parent": b.parent.name if b.parent else "",
                      "head": [round(v, 4) for v in h], "tail": [round(v, 4) for v in t],
                      "roll": round(b.roll, 4)})
    bpy.ops.object.mode_set(mode="OBJECT")
    zs, tris = [], 0
    for o in meshes:
        dg = o.evaluated_get(bpy.context.evaluated_depsgraph_get())
        me = dg.to_mesh()
        zs += [(o.matrix_world @ v.co).z for v in me.vertices]
        tris += sum(len(p.vertices) - 2 for p in me.polygons)
        dg.to_mesh_clear()
    clips = sorted(a.name for a in bpy.data.actions)
    return dict(spec, bones=bones, shipped_clips=clips, shipped_tris=tris,
                shipped_height_m=round(max(zs) - min(zs), 3), **unit_names(code))


def main():
    specs = {"version": 1, "footing_m": FOOTING_M, "hole_max_m": HOLE_MAX_M,
             "fps": 30, "metallic_max": 0.25, "roughness_min": 0.55, "unit_atlas_px": 2048,
             "houses": houses(), "units": {}}
    if "--houses" in sys.argv:
        with open(OUT, encoding="utf-8") as f:
            specs["units"] = json.load(f)["units"]
    for code, spec in ({} if specs["units"] else UNITS).items():
        specs["units"][code] = unit(code, spec)
        u = specs["units"][code]
        print("%-9s %2d bones, clips %s, %d tris, %.2f m tall" % (
            code, len(u["bones"]), u["shipped_clips"], u["shipped_tris"], u["shipped_height_m"]))
    with open(OUT, "w", encoding="utf-8") as f:
        json.dump(specs, f, ensure_ascii=False, indent=1)
        f.write("\n")
    print("wrote", os.path.relpath(OUT, ROOT), "-", len(specs["houses"]), "house types")


main()
