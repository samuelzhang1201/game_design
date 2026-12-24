"""Write the cc_art_check add-on's specs.json from what the game ships today.

    python3 tools/art_kit/extract_specs.py          # needs the bpy module (pip install bpy)
    blender -b --factory-startup --python tools/art_kit/extract_specs.py
    python3 tools/art_kit/extract_specs.py --houses # the houses alone, the units kept as they are; no bpy

The artist's Blender add-on (tools/art_kit/blender/cc_art_check/) checks a
model against the game's contract without reading the repository, so every
number it needs is copied here from the repository's own sources:

* houses — data/screens/map3d/map3d_houses.csv (type, role, footprint, roof kind) and the
  triangle ceiling of each house group (set here);
* units  — each shipped assets/3D/units/<code>/<code>.glb: its skeleton (bone
  names, rest head / tail / roll / parent, so the add-on can lay the same
  skeleton out as a template), its clips, its triangles and its rest height,
  and the ceilings of its kind (the soldiers' acceptance standard's);
* names  — the node, material and image names of each shipped .glb (glb_names.py), which
  the game's model scene depends on: the add-on's export writes them and
  checks the file it wrote, so a new delivery overwrites the .glb as it is.

Rerun it after a house row or a unit's skeleton changes, then
tools/art_kit/build_kit.py to rebuild the zip.
"""
import csv
import json
import os
import re
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import glb_names  # noqa: E402

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
BUILDINGS = os.path.join(ROOT, "assets", "3D", "buildings")
OUT = os.path.join(ROOT, "tools", "art_kit", "blender", "cc_art_check", "specs.json")

# Triangle ceilings and picture sizes per house type, set here and nowhere else:
# a new type is classed by its bulk and by how often it stands on the map. The
# footing the export adds is counted in.
HOUSE_BUDGET = {
    "byre": 3000,
    "cottage_a": 5000, "cottage_b": 5000, "cottage_c": 5000,
    "chapel": 10000,
    "church": 25000, "church_b": 25000, "church_tower": 25000,
    "palace": 63000, "palace_b": 63000, "palace_c": 63000,
    "pier": 12000, "pier_cliff": 12000, "pier_stair": 12000,
}
HOUSE_ATLAS = {"byre": 1024}
# a type the standard does not list: a ship, or a stretch of the wall the game builds itself
OTHER_BUDGET, OTHER_ATLAS = 2200, 1024
FPS = 30
FOOTING_M = 18.0     # tools/map3d/blender_houses/kit.py FOOT_M
HOLE_MAX_M = 1.0     # tests/map3d/test_map3d_houses_meshes.gd HOLE_MAX_M
GAP_MAX_M = 0.05     # the widest gap the closest camera does not show: about a pixel

# Units: the ceilings, which are set here and nowhere else (docs/art_team/兵人模型验收标准.md
# leaves them to the add-on), and the clips a shipped model carries that nothing in the game plays. Every
# other clip it carries is one a new delivery must bring too.
FOOT = {"tris": 20000, "bones_max": 100, "atlas_px": 2048}
HORSE = {"tris": 26000, "bones_max": 125, "atlas_px": 4096}
UNITS = {
    "infantry": dict(FOOT, label="步兵"),
    "heavy_infantry": dict(FOOT, label="重步兵"),
    "axemen": dict(FOOT, label="斧兵"),
    "militia": dict(FOOT, label="民兵"),
    "archers": dict(FOOT, label="弓兵", unplayed=["DODGE", "DODGE_L", "DODGE_R", "DRAW", "SPRINT"]),
    "cavalry": dict(HORSE, label="骑兵"),
    "royal": dict(HORSE, label="国王"),
    "commander": dict(HORSE, label="指挥官"),
    "courier": dict(HORSE, label="信使", tris=20000, atlas_px=2048),
    "spy": dict(HORSE, label="间谍", tris=28000, unplayed=["WALK"]),
    "artillery": dict(FOOT, label="炮组", tris=25000, atlas_px=4096),
}
LOOPS = ("MARCH", "MARCH_WALK", "GARRISON", "STANDBY", "DEFEND", "GALLOP", "IDLE", "WALK")


def houses():
    out = {}
    with open(os.path.join(ROOT, "data", "screens", "map3d", "map3d_houses.csv"), newline="") as f:
        for r in csv.DictReader(f):
            t = r["type"]
            if built_in_levels(t):
                continue
            roof = "hh_slate_" if "slate" in r["roof"] else "hh_roof_"
            out[t] = {"role": r["role"], "footprint_m": float(r["footprint_m"]),
                      "width_m": float(r["width_m"]), "depth_m": float(r["depth_m"]),
                      "height_m": float(r["height_m"]), "notes": r["notes"],
                      "tris": HOUSE_BUDGET.get(t, OTHER_BUDGET),
                      "atlas_px": HOUSE_ATLAS.get(t, 2048 if t in HOUSE_BUDGET else OTHER_ATLAS),
                      "materials": [roof + t, "hh_wall_" + t]}
            out[t].update(house_names(t))
    return out


def built_in_levels(t):
    """Whether the shipped house holds its own levels of detail on shared
    pictures (hh_<kind><level>_<type>): its own tool builds it, and the add-on,
    which delivers one mesh with its own atlas, cannot replace it."""
    path = os.path.join(BUILDINGS, t, t + ".glb")
    return os.path.exists(path) and any(re.match(r"hh_[a-z]+\d_", m) for m in glb_names.read(path)["materials"])


def house_names(t):
    """The mesh node, material and image names of the shipped house (no image:
    its pictures are its scene's own); a type with no model yet gets the names
    every house has (<type>_export, <type>_atlas)."""
    path = os.path.join(BUILDINGS, t, t + ".glb")
    if not os.path.exists(path):
        return {"object": t + "_export", "images": [t + "_atlas"]}
    n = glb_names.read(path)
    return {"object": n["meshes"][0], "materials": n["materials"], "images": n["images"]}


def unit_names(code):
    """The rig, mesh and material names of the shipped regiment, and its
    three images by role (<x>_n the normal map, <x>_mr metallic / roughness)."""
    n = glb_names.read(os.path.join(ROOT, "assets", "3D", "units", code, code + ".glb"))
    imgs = n["images"]
    role = lambda suffix: next((i for i in imgs if i.endswith(suffix)), "")
    base = next((i for i in imgs if not i.endswith(("_n", "_mr"))), "")
    return {"rig": n["roots"][0], "meshes": n["meshes"], "materials": n["materials"],
            "images": {"base": base, "normal": role("_n"), "mr": role("_mr")}}


def unit(code, spec):
    import bpy      # here, so that --houses runs without it
    path = os.path.join(ROOT, "assets", "3D", "units", code, code + ".glb")
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = FPS
    bpy.ops.import_scene.gltf(filepath=path)
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    shapes = {pb.custom_shape for pb in arm.pose.bones}     # the importer's drawing of a bone
    meshes = [o for o in bpy.data.objects if o.type == "MESH" and o not in shapes]
    # the mesh as bound: the rest pose, no clip on it
    zs = [(o.matrix_world @ v.co).z for o in meshes for v in o.data.vertices]
    tris = sum(len(p.vertices) - 2 for o in meshes for p in o.data.polygons)
    # The template's rig has its transform applied, and the shipped one is turned
    # to face its front: the bones are read with that turn in them, rolls too.
    arm.data.transform(arm.matrix_world)
    bpy.context.view_layer.objects.active = arm
    bpy.ops.object.mode_set(mode="EDIT")
    bones = [{"name": b.name, "parent": b.parent.name if b.parent else "",
              "head": [round(v, 6) for v in b.head], "tail": [round(v, 6) for v in b.tail],
              "roll": round(b.roll, 6)} for b in arm.data.edit_bones]
    bpy.ops.object.mode_set(mode="OBJECT")
    clips = sorted(a.name for a in bpy.data.actions)
    spec = dict(spec)
    unplayed = spec.pop("unplayed", [])
    return dict(spec, bones=bones, clips=[c for c in clips if c not in unplayed], optional=unplayed,
                loops=[c for c in clips if c in LOOPS], shipped_tris=tris,
                shipped_height_m=round(max(zs) - min(zs), 3), **unit_names(code))


def _lines(specs):
    """The JSON with a list of plain values, and a bone, on one line each."""
    text = json.dumps(specs, ensure_ascii=False, indent=1)
    join = lambda m: re.sub(r"\n\s*", " ", m.group(0)).replace("[ ", "[").replace(" ]", "]")
    text = re.sub(r"\[\n[^\[\]{}]*\]", join, text)
    return re.sub(r'\{\n\s*"name"[^{}]*\}', join, text)


def main():
    # the materials' bounds: the soldiers' standard, D1 (bare steel holds the top of the one
    # and the bottom of the other)
    specs = {"version": 2, "footing_m": FOOTING_M, "hole_max_m": HOLE_MAX_M, "gap_max_m": GAP_MAX_M,
             "materials_max": 5, "fps": FPS, "metallic_max": 0.5, "roughness_min": 0.3,
             "houses": houses(), "units": {}}
    if "--houses" in sys.argv:
        with open(OUT, encoding="utf-8") as f:
            specs["units"] = json.load(f)["units"]
    for code, spec in ({} if specs["units"] else UNITS).items():
        specs["units"][code] = unit(code, spec)
        u = specs["units"][code]
        print("%-9s %2d bones, clips %s, %d tris, %.2f m tall" % (
            code, len(u["bones"]), u["clips"] + u["optional"], u["shipped_tris"], u["shipped_height_m"]))
    with open(OUT, "w", encoding="utf-8") as f:
        f.write(_lines(specs) + "\n")
    print("wrote", os.path.relpath(OUT, ROOT), "-", len(specs["houses"]), "house types")


if __name__ == "__main__":
    main()
