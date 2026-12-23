"""The settlement houses from Tripo 3D, processed INSIDE Blender.

The house types are made from Tripo generations (the PAID plan, whose outputs are ours:
Tripo terms §5.2.2) of the Qwen-Image-2512 references
(tools/map3d/gen_house_refs.py), and the church keeps every version
that was exported as a VARIANT (church_b: same rank,
picked per settlement by bake_houses._pick_landmark). Everything runs in the
open Blender through the Blender MCP, every house in the one scene "Tripo_Houses":

    T = {}; exec(open("/Users/samuelzhang/game_design/tools/map3d/tripo_houses/tripo_houses.py").read(), T)
    T["load_all"]()                  # every source into the scene, fitted to its footprint
    T["build"]("cottage_a")          # one type: reduce, split, uv, bake, footing, grime
    T["export"]("cottage_a")         # assets/3D/buildings/<type>/<type>.glb + the CSV + houses.json
    T["build_all"](); T["export_all"]()

The sources are git-ignored: assets/3D/model_wip/tripo_inbox/buildings/<type>/tripo/*.glb
(~100k triangles, one 2K PBR texture each). What a type becomes:

  * REDUCED to its triangle budget (JOBS) by a collapse decimation — at map
    size a house is 10-60 px, so the silhouette carries it and the texture
    the rest; the runtime draws no normal map (kit.USE_NORMALS).
  * SPLIT into two surfaces by face: a roof (faces tilted up, above the
    eaves' share of the height) and a wall. They share ONE baked atlas, but
    their material NAMES are the runtime's roles (Map3DLayerHouses._tinted):
    hh_roof_<type> takes the roof tints of the world scene's Houses node,
    hh_slate_<type> (a slate roof) none, hh_wall_<type> the wall tints. The
    roof is surface 0 because Godot's glTF import leaves vertex colour off
    on a mesh's FIRST surface (kit.House), and the wall carries the grime.
  * BAKED: the Tripo texture's diffuse colour onto a smart-projected atlas of
    the reduced mesh (Cycles, selected to active), JOBS' size.
  * FOOTED: a stone footing kit.FOOT_M below the floor, traced from the
    walls' own cross-section just above the floor (never the mesh's box),
    kit.FOOT_PROUD out, capped at both ends so it is a
    closed solid, its UVs the nearest wall's, so it wears the wall's stone.
  * GRIMED: kit._grime's vertex colour on the wall and the footing, white on
    the roof (the foot of a wall is stained and aged).

A ROUND building from a high-detail generation (the dovecote, ROUND below) is built by the last part
of this file instead, in two halves with one step outside Blender between them:

    T["round_load"]("dovecote")      # the source as <source>_hd, on a free cell
    T["round_build"]("dovecote")     # the near level and the far levels' outlines, baked
    #   python3 tools/map3d/tripo_houses/grade_atlas.py dovecote     (the colours, and the game's two pictures)
    T["round_finish"]("dovecote")    # the lantern, the second level, posts, footings, roof and wall
    T["round_export"]("dovecote")    # assets/3D/buildings/<type>/<type>.glb + the CSV + houses.json
"""
import json
import math
import os

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector, kdtree
from mathutils.bvhtree import BVHTree

ROOT = globals().get("CC_ROOT", "/Users/samuelzhang/game_design")   # a worktree passes its own
HOUSES = ROOT + "/assets/3D/buildings/"


def _inbox(t):
    """A type's Tripo source folder: assets/3D/model_wip/tripo_inbox/<category>/<type>/tripo/."""
    return HOUSES.replace("/assets/3D/", "/assets/3D/model_wip/tripo_inbox/", 1) + t + "/tripo/"


def _work(t):
    """Blender's intermediates for a type: assets/3D/model_wip/blender_output/<category>/<type>/."""
    d = HOUSES.replace("/assets/3D/", "/assets/3D/model_wip/blender_output/", 1) + t + "/"
    os.makedirs(d, exist_ok=True)
    return d
SCENE = "Tripo_Houses"
K = {"CC_ROOT": ROOT}
exec(open(ROOT + "/tools/map3d/blender_houses/kit.py").read(), K)

# type: (source, yaw degrees turning its door to -Y, triangle budget, atlas px, roof tinted)
JOBS = {
    "cottage_a": ("cottage_a", 0, 1200, 1024, True),
    "cottage_b": ("cottage_b", 0, 1200, 1024, True),
    "cottage_c": ("cottage_c", 0, 1200, 1024, True),
    "townhouse_a": ("townhouse_a", 0, 2000, 1024, True),
    "townhouse_b": ("townhouse_b", 0, 2000, 1024, True),
    "townhouse_c": ("townhouse_c", 0, 2000, 1024, False),
    "longhouse": ("longhouse", 90, 1200, 1024, True),
    "workshop": ("workshop", 0, 1200, 1024, True),
    "barn": ("barn", 0, 1200, 1024, True),
    "byre": ("byre", 0, 1200, 1024, False),
    "chapel": ("chapel", 0, 3000, 1024, False),
    "church": ("church_v1", 0, 4500, 2048, True),
    "church_b": ("church_v3", 0, 4500, 2048, True),
    "church_tower": ("church_tower", 0, 5500, 2048, False),
}
ROOF_NZ = 0.35        # a face whose normal rises above this is roof ...
ROOF_ABOVE = 0.35     # ... when its centre stands above this share of the height
VOXEL_PER_M = 1.0 / 140.0   # the clean shell's voxel, a share of the footprint
VOXEL_MAX_M = 0.2           # never coarser than this voxel
BAKE_MARGIN = 16      # texels each island's colour is pushed out into its gutter
SLICE_Z = 0.6         # the walls' cross-section for the footing, metres above the floor
ROW_GAP = 12.0        # the scene's layout: metres between models
GAME_OFFSET = Vector((0.0, -260.0, 0.0))   # the game models: the same layout, south of the sources


def _scene():
    sc = bpy.data.scenes.get(SCENE) or bpy.data.scenes.new(SCENE)
    bpy.context.window.scene = sc
    return sc


def _rows():
    import csv
    return {r["type"]: r for r in csv.DictReader(open(ROOT + "/data/screens/map3d/map3d_houses.csv"))}


def _source_path(src):
    t, _, v = src.partition("_v")
    if v.isdigit():
        return _inbox(t) + t + "_tripo_v" + v + ".glb"
    return _inbox(src) + src + "_tripo.glb"


def _bounds(ob):
    vs = [v.co for v in ob.data.vertices]
    return (Vector((min(p.x for p in vs), min(p.y for p in vs), min(p.z for p in vs))),
            Vector((max(p.x for p in vs), max(p.y for p in vs), max(p.z for p in vs))))


def _select(ob):
    bpy.ops.object.select_all(action="DESELECT")
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def load_all():
    """Every job's source into the scene as <src>_src, joined into one mesh,
    turned by its yaw, fitted to its type's footprint, centred and stood on
    z = 0, laid out in a row per footprint class."""
    sc = _scene()
    rows = _rows()
    x, y, row_depth = 0.0, 0.0, 0.0
    for t, (src, yaw, _b, _px, _tint) in JOBS.items():
        name = src + "_src"
        if name in bpy.data.objects:
            continue
        foot = float(rows.get(t, rows.get(t.split("_")[0], {})).get("footprint_m", 20.0))
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=_source_path(src))
        new = [o for o in bpy.data.objects if o not in before]
        meshes = [o for o in new if o.type == "MESH"]
        bpy.ops.object.select_all(action="DESELECT")
        for o in meshes:
            o.select_set(True)
        bpy.context.view_layer.objects.active = meshes[0]
        bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
        if len(meshes) > 1:
            bpy.ops.object.join()
        ob = bpy.context.view_layer.objects.active
        for o in new:
            if o.name in bpy.data.objects and o != ob:
                bpy.data.objects.remove(o, do_unlink=True)
        bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
        ob.name = name
        ob.data.transform(Matrix.Rotation(math.radians(yaw), 4, "Z"))
        lo, hi = _bounds(ob)
        s = foot / max(hi.x - lo.x, hi.y - lo.y)
        ob.data.transform(Matrix.Diagonal((s, s, s, 1)) @
                          Matrix.Translation((-(lo.x + hi.x) / 2, -(lo.y + hi.y) / 2, -lo.z)))
        ob.location = (x + foot / 2, y, 0)
        x += foot + ROW_GAP
        row_depth = max(row_depth, foot)
        if x > 260:
            x, y, row_depth = 0.0, y - row_depth - ROW_GAP, 0.0
    return sorted(o.name for o in sc.objects if o.name.endswith("_src"))


def _mat(name, img):
    m = bpy.data.materials.get(name) or bpy.data.materials.new(name)
    m.use_nodes = True
    nt = m.node_tree
    for n in list(nt.nodes):
        if n.type not in ("BSDF_PRINCIPLED", "OUTPUT_MATERIAL"):
            nt.nodes.remove(n)
    b = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    it = nt.nodes.new("ShaderNodeTexImage")
    it.image = img
    nt.links.new(it.outputs["Color"], b.inputs["Base Color"])
    b.inputs["Roughness"].default_value = 0.9
    b.inputs["Metallic"].default_value = 0.0
    nt.nodes.active = it
    return m


def _reduce(ob, budget, foot):
    """A voxel remesh first — a clean closed shell, every hole and every
    loose tile gone, at foot * VOXEL_PER_M — then a collapse to the budget:
    straight onto Tripo's 100k-triangle tile-by-tile roofs, a 1% collapse
    tears them into spikes. The shell is also what closes the mesh, for
    tests/map3d/test_map3d_houses_meshes.gd allows no hole a metre across.
    The voxel is never coarser than VOXEL_MAX_M."""
    rm = ob.modifiers.new("shell", "REMESH")
    rm.mode = "VOXEL"
    rm.voxel_size = min(foot * VOXEL_PER_M, VOXEL_MAX_M)
    rm.adaptivity = 0.0
    rm.use_smooth_shade = False
    _select(ob)
    bpy.ops.object.modifier_apply(modifier=rm.name)
    _collapse(ob, budget)


def _collapse(ob, budget):
    tris = sum(len(p.vertices) - 2 for p in ob.data.polygons)
    mod = ob.modifiers.new("reduce", "DECIMATE")
    mod.decimate_type = "COLLAPSE"
    mod.ratio = min(1.0, budget / tris)
    mod.use_collapse_triangulate = True
    _select(ob)
    bpy.ops.object.modifier_apply(modifier=mod.name)


def _split(ob, t, img, tinted):
    """Slot 0 the roof, slot 1 the wall; each face by its normal and height."""
    ob.data.materials.clear()
    roof = _mat(("hh_roof_" if tinted else "hh_slate_") + t, img)
    wall = _mat("hh_wall_" + t, img)
    ob.data.materials.append(roof)
    ob.data.materials.append(wall)
    top = max(v.co.z for v in ob.data.vertices)
    n_roof = 0
    for p in ob.data.polygons:
        is_roof = p.normal.z > ROOF_NZ and p.center.z > ROOF_ABOVE * top
        p.material_index = 0 if is_roof else 1
        n_roof += is_roof
    return n_roof


def _uv(ob):
    _select(ob)
    for uv in list(ob.data.uv_layers):
        ob.data.uv_layers.remove(uv)
    ob.data.uv_layers.new(name="UVMap")
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(66), island_margin=0.004, area_weight=0.0)
    bpy.ops.object.mode_set(mode="OBJECT")


def _mean_colour(ob):
    """The mean colour of the source's own texture: what a texel the bake
    misses, and the gutters between the atlas's islands, are filled with."""
    import numpy as np
    for m in ob.data.materials:
        for n in (m.node_tree.nodes if m and m.use_nodes else []):
            if n.type == "TEX_IMAGE" and n.image is not None and n.image.size[0] > 0:
                px = np.empty(n.image.size[0] * n.image.size[1] * 4, dtype=np.float32)
                n.image.pixels.foreach_get(px)
                c = px.reshape(-1, 4)[:, :3].mean(axis=0)
                return (float(c[0]), float(c[1]), float(c[2]), 1.0)
    return (0.5, 0.5, 0.5, 1.0)


def _bake(low, high, img, extrusion):
    """Diffuse colour, selected to active, onto an atlas PRE-FILLED with the
    source's mean colour and never cleared: on a black ground the gutters
    and the missed texels bleed black into every mip (a
    palace reads speckled)."""
    import numpy as np
    fill = _mean_colour(high)
    img.pixels.foreach_set(np.tile(np.array(fill, dtype=np.float32), img.size[0] * img.size[1]))
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = 4
    try:
        sc.cycles.device = "GPU"
    except TypeError:
        pass
    bk = sc.render.bake
    bk.use_selected_to_active = True
    bk.cage_extrusion = extrusion
    bk.max_ray_distance = extrusion * 4
    bk.margin = BAKE_MARGIN
    bk.use_pass_direct = False
    bk.use_pass_indirect = False
    bk.use_pass_color = True
    high.hide_set(False)
    high.hide_render = False
    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    bpy.ops.object.bake(type="DIFFUSE", pass_filter={"COLOR"}, use_clear=False, margin=BAKE_MARGIN)
    img.filepath_raw = _work(low["house_type"]) + low["house_type"] + "_atlas.png"
    img.file_format = "PNG"
    img.save()


def _loops_at(ob, z):
    """The mesh's cross-section at height z as closed 2-D loops (lists of
    (x, y)), from a bisect of a copy."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    res = bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:],
                                 plane_co=(0, 0, z), plane_no=(0, 0, 1))
    edges = [e for e in res["geom_cut"] if isinstance(e, bmesh.types.BMEdge)]
    adj = {}
    for e in edges:
        a, b = e.verts
        adj.setdefault(a, []).append(b)
        adj.setdefault(b, []).append(a)
    seen, loops = set(), []
    for start in adj:
        if start in seen or len(adj[start]) != 2:
            continue
        loop, prev, cur = [], None, start
        while cur not in seen:
            seen.add(cur)
            loop.append((cur.co.x, cur.co.y))
            nxt = [n for n in adj.get(cur, []) if n is not prev and len(adj.get(n, [])) == 2]
            if not nxt:
                loop = []
                break
            prev, cur = cur, nxt[0]
        if len(loop) >= 3 and cur is start:
            loops.append(loop)
    bm.free()
    return loops


def _area(pts):
    return 0.5 * sum(pts[i][0] * pts[(i + 1) % len(pts)][1] - pts[(i + 1) % len(pts)][0] * pts[i][1]
                     for i in range(len(pts)))


def _inside(p, poly):
    c = False
    for i in range(len(poly)):
        (x1, y1), (x2, y2) = poly[i], poly[i - 1]
        if (y1 > p[1]) != (y2 > p[1]) and p[0] < (x2 - x1) * (p[1] - y1) / (y2 - y1) + x1:
            c = not c
    return c


def _hull(pts):
    pts = sorted(set(pts))
    if len(pts) < 3:
        return pts

    def half(ps):
        h = []
        for p in ps:
            while len(h) >= 2 and ((h[-1][0] - h[-2][0]) * (p[1] - h[-2][1]) -
                                   (h[-1][1] - h[-2][1]) * (p[0] - h[-2][0])) <= 0:
                h.pop()
            h.append(p)
        return h
    lo, up = half(pts), half(reversed(pts))
    return lo[:-1] + up[:-1]


def _simplify(pts, tol):
    """Drop points closer than tol to the line through their neighbours."""
    out = list(pts)
    changed = True
    while changed and len(out) > 4:
        changed = False
        for i in range(len(out)):
            a, b, c = Vector(out[i - 1]), Vector(out[i]), Vector(out[(i + 1) % len(out)])
            ac = c - a
            if ac.length < 1e-6:
                continue
            d = abs(ac.x * (b - a).y - ac.y * (b - a).x) / ac.length
            if d < tol:
                out.pop(i)
                changed = True
                break
    return out


def _footing(ob, slot=1):
    """A closed prism under each outer wall loop, from kit.FOOT_TOP above the
    floor to kit.FOOT_M below it, kit.FOOT_PROUD proud of the wall; material
    `slot` (the wall), UVs from the nearest wall vertex near the floor."""
    loops = [l for l in _loops_at(ob, SLICE_Z) if abs(_area(l)) > 4.0]
    outer = [l for l in loops if not any(m is not l and _inside(l[0], m) for m in loops)]
    if not outer:
        outer = [_hull([(v.co.x, v.co.y) for v in ob.data.vertices if v.co.z < SLICE_Z * 2])]
    uvl = ob.data.uv_layers.active.data
    wall_loops = [li for p in ob.data.polygons if p.material_index == 1 for li in p.loop_indices
                  if ob.data.vertices[ob.data.loops[li].vertex_index].co.z < 3.0]
    kd = kdtree.KDTree(len(wall_loops))
    for li in wall_loops:   # only the wall's foot: the eaves' roof UVs would paint the footing orange
        co = ob.data.vertices[ob.data.loops[li].vertex_index].co
        kd.insert((co.x, co.y, co.z * 4.0), li)
    kd.balance()
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    uv_layer = bm.loops.layers.uv.active
    added = 0
    for poly in outer:
        poly = _simplify(poly, 0.12)
        if _area(poly) < 0:
            poly = poly[::-1]
        ring = K["_offset"](poly, K["FOOT_PROUD"])
        top = [bm.verts.new((x, y, K["FOOT_TOP"])) for x, y in ring]
        bot = [bm.verts.new((x, y, -K["FOOT_M"])) for x, y in ring]
        n = len(ring)
        faces = [bm.faces.new((bot[i], bot[(i + 1) % n], top[(i + 1) % n], top[i])) for i in range(n)]
        faces.append(bm.faces.new(top))
        faces.append(bm.faces.new(bot[::-1]))
        for f in faces:
            f.material_index = slot
            f.normal_update()
            for lp in f.loops:
                co = lp.vert.co
                _, idx, _ = kd.find((co.x, co.y, max(co.z, 0.0) * 4.0))
                lp[uv_layer].uv = uvl[idx].uv
        added += len(faces)
    bm.to_mesh(ob.data)
    bm.free()
    return len(outer), added


def _grime(ob):
    me = ob.data
    for a in list(me.color_attributes):
        me.color_attributes.remove(a)
    col = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    me.color_attributes.active_color = col
    me.color_attributes.render_color_index = 0
    for p in me.polygons:
        for li in p.loop_indices:
            co = me.vertices[me.loops[li].vertex_index].co
            col.data[li].color = (1, 1, 1, 1) if p.material_index == 0 else K["_grime"](co)


def build(t):
    """One type from its source, in place beside it as <type>_game."""
    _scene()
    src_name, _yaw, budget, px, tinted = JOBS[t]
    src = bpy.data.objects[src_name + "_src"]
    for n in (t + "_game", t + "_high"):
        if n in bpy.data.objects:
            bpy.data.objects.remove(bpy.data.objects[n], do_unlink=True)
    high = src.copy()
    high.data = src.data.copy()
    high.name = t + "_high"
    bpy.context.scene.collection.objects.link(high)
    low = src.copy()
    low.data = src.data.copy()
    low.name = t + "_game"
    low["house_type"] = t
    bpy.context.scene.collection.objects.link(low)
    lo0, hi0 = _bounds(src)
    _reduce(low, budget, max(hi0.x - lo0.x, hi0.y - lo0.y))
    img = bpy.data.images.get(t + "_atlas")
    if img is not None:
        bpy.data.images.remove(img)
    img = bpy.data.images.new(t + "_atlas", px, px)
    n_roof = _split(low, t, img, tinted)
    _uv(low)
    lo, hi = _bounds(low)
    _bake(low, high, img, extrusion=max(0.1, 0.012 * (hi - lo).length))
    loops, fpf = _footing(low)
    _grime(low)
    bpy.data.objects.remove(high, do_unlink=True)
    low.location = src.location + GAME_OFFSET
    tris = sum(len(p.vertices) - 2 for p in low.data.polygons)
    return {"type": t, "tris": tris, "roof_faces": n_roof, "footing_loops": loops,
            "size": [round(hi.x - lo.x, 1), round(hi.y - lo.y, 1), round(hi.z, 1)]}


def export(t):
    """kit.export's glb, CSV sizes and houses.json, the source marked tripo."""
    ob = bpy.data.objects[t + "_game"]
    out = K["export"](ob, t)
    path = HOUSES + "houses.json"
    man = json.load(open(path))
    man[t]["source"] = "tripo"
    with open(path, "w") as f:
        json.dump(man, f, indent=1, sort_keys=True)
        f.write("\n")
    return out


def build_all():
    return [build(t) for t in JOBS]


def export_all():
    return [export(t) for t in JOBS]


LAYOUT = [
    ["cottage_a", "cottage_b", "cottage_c", "townhouse_a", "townhouse_b", "townhouse_c"],
    ["longhouse", "workshop", "barn", "byre", "chapel"],
    ["church", "church_b", "church_tower"],
]


def arrange():
    """Each type's source and, just in front of it (-Y), its game model; one
    row per LAYOUT line, spaced by the row's biggest footprint."""
    rows = _rows()
    y = 0.0
    for line in LAYOUT:
        feet = [float(rows.get(t, rows.get(t.split("_")[0], {})).get("footprint_m", 20.0)) for t in line]
        big = max(feet)
        x = 0.0
        for t, foot in zip(line, feet):
            src = bpy.data.objects.get(JOBS[t][0] + "_src")
            game = bpy.data.objects.get(t + "_game")
            if src is not None:
                src.hide_set(False)
                src.location = (x + foot / 2, y - big / 2, 0)
            if game is not None:
                game.location = (x + foot / 2, y - big * 1.5 - ROW_GAP / 2, 0)
            x += foot + ROW_GAP
        y -= 2 * big + ROW_GAP * 2.5
    return y


# ---------------------------------------------------------------------------------------------------
# A round building from a HIGH-DETAIL generation: the dovecote.
#
# Its source has about five million triangles and 4K PBR pictures. It is not fitted to a footprint
# and joined with the houses above: it is worked at its own place in its own units, the building
# about 1 high, and comes to metres at export. In this part a height is a share of the building's
# height above its floor; a radius or a distance is in the source's units.
# ---------------------------------------------------------------------------------------------------
DECIKIT = "~/.claude/skills/blender-decimate-quality/scripts/decikit.py"   # as tools/units3d/cavalry_arp loads it
HD_VOXEL = 0.008       # the shell's voxel: the masonry's relief goes to the normal map
HD_CAGE = 0.012        # the bake's cage, out along the smooth normals
HD_ATLAS = 2048
HD_SAMPLES = 8
HD_SHARP = math.radians(35.0)   # an edge bent further than this is hard
HD_FLAT = math.radians(5.0)     # triangle pairs flatter than this may swap their diagonal
HD_PACK = 0.0015       # added round each island of the atlas: 3 texels, 6 between two islands
HD_PASSES = ("normal", "colour", "roughness")
REACH = 0.7            # a measuring ray starts this far from the axis, outside any wall
PROUD = 0.004          # the far levels' outline and the footing stand this far outside the wall
NEAR_V = 0.86          # the near level's islands stay under this row of the atlas
STRIP = (0.870, 0.994)   # the rows above it: one strip round the building for the far levels
STRIP_CAGE, STRIP_MARGIN = 0.03, 5
FOOT_ROWS = (0.08, 0.20)   # the wall's heights the footing repeats, turned over ring by ring
DOOR_SKIP = 0.075      # share of the round left out of the footing's picture on either side of the door
WELD = 0.004           # the needles the hole cut leaves are welded
CUT_WELD = (0.006, 0.0035)   # as are the points this near the lantern's two cuts, at this distance

ROUND = {
    "dovecote": {
        "source": "dovecote",        # tripo_inbox/buildings/<source>/<source>_tripo.glb
        "height_m": 14.0,
        "collapse": (3750, 1750),    # the collapses' targets: the near level before its holes, the second from the near one
        "caps": (5000, 1900),        # and what the two may have when they are audited, holes and lantern cut
        # the pigeon holes: the row of rays that finds them, how far a hole stands back from the wall,
        # and the wedge cut for each: its heights and its radii
        "hole_row": 0.41, "hole_dip": 0.012, "hole_span": (0.385, 0.430), "hole_radii": (0.316, 0.41),
        "door_rows": (0.04, 0.34),   # where a door is looked for
        "door_back": 0.008,          # and how far it stands back from the wall
        "wall_top": 0.445,           # up to here the far levels' outline is the wall's one radius
        "roof": (0.462, 0.78),       # the cone: what looks up between these heights is slate
        "cap": 0.866,                # from here up the lantern's little roof: slate
        "lantern": (0.797, 0.862),   # the near levels' open lantern, floor to ceiling
        "far_lantern": (0.775, 0.86),   # the same on the turned outline
        "posts": (6, 0.079, 0.018),  # the lantern's posts: how many, how far from the axis, how thick
        # the far levels: the outline's heights and the number of sides, third level and fourth
        "outlines": ((0.0, 0.385, 0.445, 0.455, 0.47, 0.775, 0.86, 0.878, 0.992), (0.0, 0.445, 0.47, 0.775, 0.878, 0.992)),
        "sides": (24, 10),
        # the strip's kinds, each up to an outline height: 0 stone, 1 slate, 2 timber
        "strip_kinds": ((0.455, 0), (0.775, 1), (0.86, 2), (0.992, 1)),
        "footings": ((9, 16), (9, 10), (3, 8), (1, 6)),   # each level's footing: rings and sides
    },
}
_MEASURED = {}


def _dk():
    """The decimation kit of the blender-decimate-quality skill."""
    import importlib.util
    import sys
    if "decikit" not in sys.modules:
        spec = importlib.util.spec_from_file_location("decikit", os.path.expanduser(DECIKIT))
        dk = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(dk)
        sys.modules["decikit"] = dk
    return sys.modules["decikit"]


def _drop(name):
    ob = bpy.data.objects.get(name)
    if ob is not None:
        me = ob.data
        bpy.data.objects.remove(ob)
        bpy.data.meshes.remove(me)


def _copy(ob, name):
    new = ob.copy()
    new.data = ob.data.copy()
    new.name = new.data.name = name
    bpy.context.scene.collection.objects.link(new)
    return new


def round_load(t):
    """The type's source as ONE mesh, <source>_hd, on a free cell of the scene (kit._free_slot)."""
    _scene()
    src = ROUND[t]["source"]
    name = src + "_hd"
    if name in bpy.data.objects:
        return bpy.data.objects[name]
    before = set(bpy.data.objects)
    bpy.ops.import_scene.gltf(filepath=_inbox(src).replace("/tripo/", "/") + src + "_tripo.glb")
    new = [o for o in bpy.data.objects if o not in before]
    meshes = [o for o in new if o.type == "MESH"]
    bpy.ops.object.select_all(action="DESELECT")
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.parent_clear(type="CLEAR_KEEP_TRANSFORM")
    if len(meshes) > 1:
        bpy.ops.object.join()
    high = bpy.context.view_layer.objects.active
    bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
    for o in new:
        if o.type != "MESH" and o.name in bpy.data.objects:
            bpy.data.objects.remove(o)
    high.name = high.data.name = name
    high.location = K["_free_slot"](name)
    bpy.context.view_layer.update()
    return high


def _ring(bvh, centre, z, count):
    """The wall's radius round a centre at one height, seen by `count` level rays from outside."""
    out = np.zeros(count)
    for i in range(count):
        a = 2 * math.pi * i / count
        way = Vector((math.cos(a), math.sin(a), 0.0))
        hit = bvh.ray_cast(Vector((centre[0], centre[1], z)) + way * REACH, -way, REACH)
        out[i] = REACH - hit[3] if hit[0] is not None else 0.0
    return out


def _measure(t):
    """What the source's own shape says: its floor and top, the axis of the wall's ring, the wall's
    radius by height, the door, and the pigeon holes as spans of the round."""
    job = ROUND[t]
    high = bpy.data.objects[job["source"] + "_hd"]
    bvh = BVHTree.FromObject(high, bpy.context.evaluated_depsgraph_get())
    co = np.empty(len(high.data.vertices) * 3, dtype=np.float32)
    high.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    lo, top = float(co[:, 2].min()), float(co[:, 2].max())

    def z(zf):
        return lo + zf * (top - lo)
    axis = (0.0, 0.0)
    turn = 2 * math.pi * np.arange(360) / 360
    for _ in range(3):   # the circle through the wall's ring at a fifth of the height, by least squares
        r = _ring(bvh, axis, z(0.2), 360)
        seen = r > 0.0
        pts = np.column_stack((axis[0] + r * np.cos(turn), axis[1] + r * np.sin(turn)))[seen]
        keep = pts[abs(r[seen] - np.median(r[seen])) < 0.012]
        fit = np.linalg.lstsq(np.column_stack((2 * keep[:, 0], 2 * keep[:, 1], np.ones(len(keep)))),
                              (keep ** 2).sum(1), rcond=None)[0]
        axis = (float(fit[0]), float(fit[1]))
    profile = {round(float(zf), 3): float(np.median(_ring(bvh, axis, z(zf), 120))) for zf in np.arange(0.005, 1.0, 0.005)}
    wall = float(np.median(_ring(bvh, axis, z(0.2), 360)))
    # the door: where the wall stands back, in more than half of the rows between knee and head
    first = job["door_rows"][0]
    back = np.array([_ring(bvh, axis, z(zf), 720) < wall - job["door_back"] for zf in np.arange(first, job["door_rows"][1], 0.01)])
    cols = np.where(back.mean(0) > 0.5)[0]
    ang = cols * 0.5
    mid = math.degrees(math.atan2(np.sin(np.radians(ang)).mean(), np.cos(np.radians(ang)).mean())) % 360
    tall = np.where(back[:, cols].mean(1) > 0.5)[0]
    door = {"deg": round(mid, 1), "half_deg": round(float(np.ptp(((ang - mid + 180) % 360) - 180)) / 2, 1),
            "z0": round(first + 0.01 * float(tall.min()), 2), "z1": round(first + 0.01 * float(tall.max()), 2)}
    # The holes are found and cut round the middle of the foot's box, not round the wall's axis (the
    # door's step pulls that middle toward the door), so they are deeper on the door's side.
    foot = co[co[:, 2] < z(0.08)]
    middle = (float((foot[:, 0].min() + foot[:, 0].max()) / 2), float((foot[:, 1].min() + foot[:, 1].max()) / 2))
    r = _ring(bvh, middle, z(job["hole_row"]), 720)
    dip = r < np.median(r) - job["hole_dip"]
    holes = []
    for s in np.where(dip & ~np.roll(dip, 1))[0]:
        e = int(s)
        while dip[(e + 1) % 720]:
            e += 1
        holes.append((((s + e) / 2) % 720, e - int(s) + 1))   # its middle and its width, in half degrees
    return {"lo": lo, "top": top, "axis": axis, "wall": wall, "profile": profile, "door": door,
            "middle": middle, "holes": holes}


def _measured(t):
    if t not in _MEASURED:
        _MEASURED[t] = _measure(t)
    return _MEASURED[t]


def _z(m, zf):
    return m["lo"] + zf * (m["top"] - m["lo"])


def _zf(m, z):
    return (z - m["lo"]) / (m["top"] - m["lo"])


def _largest(ob):
    """Only the largest connected part stays: the shell of a source also wraps its loose crumbs."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    seen, parts = set(), []
    for v in bm.verts:
        if v.index in seen:
            continue
        stack, part = [v], [v]
        seen.add(v.index)
        while stack:
            a = stack.pop()
            for e in a.link_edges:
                b = e.other_vert(a)
                if b.index not in seen:
                    seen.add(b.index)
                    stack.append(b)
                    part.append(b)
        parts.append(part)
    big = max(parts, key=len)
    crumbs = [v for part in parts if part is not big for v in part]
    if crumbs:
        bmesh.ops.delete(bm, geom=crumbs, context="VERTS")
    bm.to_mesh(ob.data)
    bm.free()
    ob.data.update()
    return len(parts) - 1


def _shell_low(high, name, budget):
    """A copy of the source reduced to the budget: a voxel shell (a clean closed surface), its
    largest part, the kit's clean-up, a collapse in halving passes, and the diagonals of flat pairs
    turned to the better split. The shell is kept, hidden, as <name>__shell: the surface one sees,
    which the collapse is audited against."""
    dk = _dk()
    _drop(name)
    _drop(name + "__shell")
    low = _copy(high, name)
    rm = low.modifiers.new("shell", "REMESH")
    rm.mode, rm.voxel_size, rm.adaptivity = "VOXEL", HD_VOXEL, 0.0
    _select(low)
    bpy.ops.object.modifier_apply(modifier=rm.name)
    report = {"shell_tris": dk.tris(low), "crumbs": _largest(low), "preflight": dk.preflight(low)}
    shell = _copy(low, name + "__shell")
    shell.hide_render = True
    shell.hide_set(True)
    report["passes"] = len(dk.decimate(low, budget, max_step=0.5)["passes"])
    _select(low)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.mesh.beautify_fill(angle_limit=HD_FLAT)
    bpy.ops.object.mode_set(mode="OBJECT")
    return low, report


def _cut_holes(low, m, job):
    """Each pigeon hole cut into the reduced wall as a wedge-shaped box (the shell closed them)."""
    r_back, r_out = job["hole_radii"]
    z0, z1 = _z(m, job["hole_span"][0]), _z(m, job["hole_span"][1])
    cx, cy = m["middle"]
    bm = bmesh.new()
    for c, w in m["holes"]:
        a0, a1 = 2 * math.pi * (c - w / 2) / 720, 2 * math.pi * (c + w / 2) / 720
        v = [bm.verts.new((cx + r * math.cos(a), cy + r * math.sin(a), z))
             for z in (z0, z1) for a in (a0, a1) for r in (r_back, r_out)]
        for q in ((0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)):
            bm.faces.new([v[i] for i in q])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new(low.name + "__cutter")
    bm.to_mesh(me)
    bm.free()
    cutter = bpy.data.objects.new(me.name, me)
    bpy.context.scene.collection.objects.link(cutter)
    cutter.location = low.location
    bpy.context.view_layer.update()
    mod = low.modifiers.new("holes", "BOOLEAN")
    mod.operation, mod.object, mod.solver = "DIFFERENCE", cutter, "EXACT"
    _select(low)
    bpy.ops.object.modifier_apply(modifier=mod.name)
    bpy.data.objects.remove(cutter)
    bpy.data.meshes.remove(me)
    bm = bmesh.new()
    bm.from_mesh(low.data)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
    bm.to_mesh(low.data)
    bm.free()
    return len(m["holes"])


def _weld(ob, verts=None, dist=WELD):
    """Weld the points nearer than `dist` (all of them, or those `verts` picks) and triangulate."""
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.remove_doubles(bm, verts=[v for v in bm.verts if verts is None or verts(v)], dist=dist)
    bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
    bmesh.ops.triangulate(bm, faces=bm.faces)
    open_edges = sum(1 for e in bm.edges if len(e.link_faces) != 2)
    bm.to_mesh(ob.data)
    bm.free()
    return open_edges


def _shade(ob):
    """Smooth, hard above HD_SHARP, weighted normals: the shading the normal map is baked for."""
    _select(ob)
    if ob.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        e.smooth = not (len(e.link_faces) == 2 and e.calc_face_angle(0) > HD_SHARP)
    bm.to_mesh(ob.data)
    bm.free()
    mod = ob.modifiers.new("wn", "WEIGHTED_NORMAL")
    mod.keep_sharp = True
    mod.weight = 50
    bpy.ops.object.modifier_apply(modifier=mod.name)


def _cage(low, offset):
    """The bake's cage: the low model pushed out along its smooth normals. The low model's own split
    normals jump at every hard edge, and a cage made from them leaves gaps there."""
    _drop(low.name + "__cage")
    cage = _copy(low, low.name + "__cage")
    bm = bmesh.new()
    bm.from_mesh(cage.data)
    bm.normal_update()
    for v in bm.verts:
        v.co += v.normal * offset
    bm.to_mesh(cage.data)
    bm.free()
    cage.hide_render = True
    return cage


def _hd_material(low):
    """One material with three pictures, named <low>_colour, _normal and _roughness."""
    mat = bpy.data.materials.get(low.name) or bpy.data.materials.new(low.name)
    mat.use_nodes = True
    nt = mat.node_tree
    nt.nodes.clear()
    out = nt.nodes.new("ShaderNodeOutputMaterial")
    bsdf = nt.nodes.new("ShaderNodeBsdfPrincipled")
    nt.links.new(bsdf.outputs[0], out.inputs[0])
    bsdf.inputs["Metallic"].default_value = 0.0
    for key, colour in zip(HD_PASSES, ((0.5, 0.5, 1.0, 1.0), (0.5, 0.5, 0.5, 1.0), (0.8, 0.8, 0.8, 1.0))):
        old = bpy.data.images.get("%s_%s" % (low.name, key))
        if old is not None:
            bpy.data.images.remove(old)
        img = bpy.data.images.new("%s_%s" % (low.name, key), HD_ATLAS, HD_ATLAS, alpha=False, float_buffer=False)
        img.generated_color = colour
        if key != "colour":
            img.colorspace_settings.name = "Non-Color"
        node = nt.nodes.new("ShaderNodeTexImage")
        node.name, node.image = key, img
    nt.links.new(nt.nodes["colour"].outputs[0], bsdf.inputs["Base Color"])
    nt.links.new(nt.nodes["roughness"].outputs[0], bsdf.inputs["Roughness"])
    bump = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(nt.nodes["normal"].outputs[0], bump.inputs["Color"])
    nt.links.new(bump.outputs[0], bsdf.inputs["Normal"])
    low.data.materials.clear()
    low.data.materials.append(mat)
    return mat


def _hd_bake(low, high, cage, key, clear, margin):
    """One of HD_PASSES from the source onto the low model's picture, through the cage. For the
    colour the source's metallic is cut: Cycles' diffuse colour is base colour x (1 - metallic), and
    a building of stone, slate and timber has no metal."""
    sc = bpy.context.scene
    sc.render.engine = "CYCLES"
    sc.cycles.samples = HD_SAMPLES
    try:
        sc.cycles.device = "GPU"
    except TypeError:
        pass
    nodes = low.data.materials[0].node_tree.nodes
    for n in nodes:
        n.select = False
    nodes[key].select = True
    nodes.active = nodes[key]
    hidden = high.hide_get()
    high.hide_set(False)
    high.hide_render = False
    cut = []
    if key == "colour":
        for mat in high.data.materials:
            for n in mat.node_tree.nodes:
                if n.type == "BSDF_PRINCIPLED":
                    for link in list(n.inputs["Metallic"].links):
                        cut.append((mat, link.from_socket, n.inputs["Metallic"]))
                        mat.node_tree.links.remove(link)
                    n.inputs["Metallic"].default_value = 0.0
    bpy.ops.object.select_all(action="DESELECT")
    high.select_set(True)
    low.select_set(True)
    bpy.context.view_layer.objects.active = low
    bk = sc.render.bake
    bk.use_selected_to_active = True
    bk.use_cage = True
    bk.cage_object = cage
    bk.cage_extrusion = 0.0
    bk.max_ray_distance = 0.0
    bk.margin = margin
    bk.margin_type = "EXTEND"
    bk.use_clear = clear
    try:
        if key == "normal":
            bk.normal_space = "TANGENT"
            bpy.ops.object.bake(type="NORMAL")
        elif key == "colour":
            bk.use_pass_direct = bk.use_pass_indirect = False
            bk.use_pass_color = True
            bpy.ops.object.bake(type="DIFFUSE")
        else:
            bpy.ops.object.bake(type="ROUGHNESS")
    finally:
        for mat, a, b in cut:
            mat.node_tree.links.new(a, b)
        high.hide_set(hidden)


def _radius(m, job, zf):
    """The far levels' outline: the wall's radius, the source's own above the wall, the cone's top
    through the lantern, a point at the top."""
    if zf <= job["wall_top"]:
        return m["wall"] + PROUD
    if zf >= 0.99:
        return 0.0
    if job["roof"][1] <= zf <= job["lantern"][1]:
        return _radius(m, job, job["far_lantern"][0])
    return max(r for k, r in m["profile"].items() if abs(k - zf) <= 0.0051) + PROUD


def _strip_rows(m, job):
    """The strip's row of the atlas for each height of the outline: by the length along the outline."""
    outline = job["outlines"][0]
    pts = [(_radius(m, job, zf), zf) for zf in outline]
    along = [0.0]
    for a, b in zip(pts, pts[1:]):
        along.append(along[-1] + math.hypot(b[0] - a[0], b[1] - a[1]))
    return {zf: STRIP[0] + (STRIP[1] - STRIP[0]) * d / along[-1] for zf, d in zip(outline, along)}


def _wall_row(m, job, zf):
    """The strip's row for a height of the wall below the holes."""
    rows, first = _strip_rows(m, job), job["outlines"][0][1]
    return rows[0.0] + (rows[first] - rows[0.0]) * zf / first


def _seam(m):
    """The strip's seam is at the back, opposite the door, so the door is at the strip's half."""
    return math.radians(m["door"]["deg"] + 180.0)


def _revolve(t, level, near):
    """A far level: its outline turned round the axis, its UVs on the strip, the near level's
    material; hard along the rings where the outline turns, soft round the building."""
    job, m = ROUND[t], _measured(t)
    heights, sides = job["outlines"][level - 2], job["sides"][level - 2]
    rows, a0 = _strip_rows(m, job), _seam(m)
    cx, cy = m["axis"]
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    grid = []
    for zf in heights:
        r = _radius(m, job, zf)
        if r == 0.0:
            grid.append([bm.verts.new((cx, cy, _z(m, zf)))] * sides)
        else:
            grid.append([bm.verts.new((cx + r * math.cos(a0 + 2 * math.pi * i / sides),
                                       cy + r * math.sin(a0 + 2 * math.pi * i / sides), _z(m, zf))) for i in range(sides)])
    for j in range(len(heights) - 1):
        for i in range(sides):
            k = (i + 1) % sides
            corners, seen = [], set()
            for v, ci, cj in ((grid[j][i], i, j), (grid[j][k], i + 1, j), (grid[j + 1][k], i + 1, j + 1), (grid[j + 1][i], i, j + 1)):
                if v not in seen:           # the apex is one point: a triangle there
                    seen.add(v)
                    corners.append((v, ci, cj))
            f = bm.faces.new([c[0] for c in corners])
            for loop, (_v, ci, cj) in zip(f.loops, corners):
                loop[uv].uv = (ci / sides, rows[heights[cj]])
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    for f in bm.faces:
        f.smooth = True
    for e in bm.edges:
        level_edge = abs(e.verts[0].co.z - e.verts[1].co.z) < 1e-6
        e.smooth = not (level_edge and len(e.link_faces) == 2 and e.calc_face_angle(0) > HD_SHARP)
    name = "%s_lod%d" % (t, level)
    _drop(name)
    me = bpy.data.meshes.new(name)
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    bpy.context.scene.collection.objects.link(ob)
    ob.location = near.location
    me.materials.append(near.data.materials[0])
    bpy.context.view_layer.update()
    return ob


def _at_door(m, p, inside):
    """Whether a face's centre lies in the door's opening, `inside` degrees and heights within it."""
    door, c = m["door"], p.center
    ang = math.degrees(math.atan2(c.y - m["axis"][1], c.x - m["axis"][0])) % 360
    off = abs(((ang - door["deg"] + 180) % 360) - 180)
    return (off < door["half_deg"] + inside[0] and door["z0"] + inside[1] < _zf(m, c.z) < door["z1"] + inside[2]
            and math.hypot(c.x - m["axis"][0], c.y - m["axis"][1]) < m["wall"] - 0.006)


def _kinds(ob, m, job):
    """0 stone, 1 slate, 2 timber for each triangle: by its height, by which way it looks, and the
    door's boards."""
    out = []
    for p in ob.data.polygons:
        zf = _zf(m, p.center.z)
        if (job["roof"][0] < zf < job["roof"][1] and p.normal.z > 0.15) or zf > job["cap"]:
            out.append(1)
        elif job["roof"][1] <= zf <= job["cap"] or _at_door(m, p, (1.0, -0.03, 0.01)):
            out.append(2)
        else:
            out.append(0)
    return out


def _timber_patch(ob, m):
    """A small square of the door's boards in the atlas, inside the door's largest triangle: the
    lantern's new timber (its floor, its ceiling, its posts) is laid on it. Its four corners."""
    uv = ob.data.uv_layers.active.data
    best = None
    for p in ob.data.polygons:
        if not _at_door(m, p, (-1.5, 0.01, -0.02)):
            continue
        a, b, c = (Vector(uv[i].uv) for i in p.loop_indices)
        la, lb, lc = (b - c).length, (a - c).length, (a - b).length
        if la + lb + lc < 1e-9:
            continue
        inradius = abs((b - a).cross(c - a)) / (la + lb + lc)
        if best is None or inradius > best[0]:
            best = (inradius, (a * la + b * lb + c * lc) / (la + lb + lc))
    h, c = best[0] * 0.6, best[1]
    return [(c.x - h, c.y - h), (c.x + h, c.y - h), (c.x + h, c.y + h), (c.x - h, c.y + h)]


def _lids(bm, uv, z, up, patch):
    """A level lid on every open loop at this height, wearing the timber patch."""
    edges = [e for e in bm.edges if len(e.link_faces) == 1 and all(abs(v.co.z - z) < 1e-5 for v in e.verts)]
    at = {}
    for e in edges:
        for v in e.verts:
            at.setdefault(v, []).append(e)
    seen, made = set(), []
    for start in list(at):
        if start in seen:
            continue
        loop, v, came = [start], start, None
        seen.add(start)
        while True:
            e = next(x for x in at[v] if x is not came)
            v, came = e.other_vert(v), e
            if v is start:
                break
            seen.add(v)
            loop.append(v)
        turns_left = sum(p.co.x * q.co.y - q.co.x * p.co.y for p, q in zip(loop, loop[1:] + loop[:1])) > 0
        f = bm.faces.new(loop if turns_left == up else loop[::-1])
        f.smooth = False
        f.material_index = loop[0].link_faces[0].material_index
        for k, corner in enumerate(f.loops):
            corner[uv].uv = patch[k % 4]
        made.append(f)
    bmesh.ops.triangulate(bm, faces=made, quad_method="BEAUTY", ngon_method="BEAUTY")
    return len(made)


def _open_lantern(ob, m, span, patch, bisect):
    """The lantern is opened: what lies between its floor and its ceiling goes (the shell's thick
    posts, which leave only slits), and the stubs are closed level. The near level is cut at the two
    heights first; a turned outline has rings there already."""
    za, zb = _z(m, span[0]), _z(m, span[1])
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    uv = bm.loops.layers.uv.verify()
    if bisect:
        for z in (za, zb):
            bmesh.ops.bisect_plane(bm, geom=bm.verts[:] + bm.edges[:] + bm.faces[:], dist=1e-6,
                                   plane_co=(0, 0, z), plane_no=(0, 0, 1))
    gone = [f for f in bm.faces if za + 1e-6 < f.calc_center_median().z < zb - 1e-6]
    bmesh.ops.delete(bm, geom=gone, context="FACES")
    bmesh.ops.delete(bm, geom=[v for v in bm.verts if not v.link_faces], context="VERTS")
    lids = _lids(bm, uv, za, True, patch) + _lids(bm, uv, zb, False, patch)
    if bisect:
        bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()
    return lids


def _posts(ob, m, job, span, patch):
    """The lantern's posts: square, closed boxes from the floor to the ceiling, a little into both."""
    count, at, wide = job["posts"]
    za, zb = _z(m, span[0]) - 0.002, _z(m, span[1]) + 0.002
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    uv = bm.loops.layers.uv.verify()
    for k in range(count):
        a = 2 * math.pi * (k + 0.5) / count
        c = Vector((m["axis"][0] + at * math.cos(a), m["axis"][1] + at * math.sin(a), 0.0))
        out, along = Vector((math.cos(a), math.sin(a), 0.0)) * wide / 2.0, Vector((-math.sin(a), math.cos(a), 0.0)) * wide / 2.0
        ring = [c - out - along, c + out - along, c + out + along, c - out + along]
        low = [bm.verts.new((p.x, p.y, za)) for p in ring]
        top = [bm.verts.new((p.x, p.y, zb)) for p in ring]
        faces = [bm.faces.new((low[j], low[(j + 1) % 4], top[(j + 1) % 4], top[j])) for j in range(4)]
        faces += [bm.faces.new(low[::-1]), bm.faces.new(top)]
        for f in faces:
            f.smooth = False
            for j, corner in enumerate(f.loops):
                corner[uv].uv = patch[j]
    bmesh.ops.triangulate(bm, faces=bm.faces)
    bm.to_mesh(ob.data)
    bm.free()


def _round_footing(ob, m, job, rings, sides):
    """A round footing kit.FOOT_M deep under the wall, open below, in `rings` rings: each wears the
    wall's FOOT_ROWS from the strip, every other ring turned over so that the rows meet, and leaves
    out the door's columns."""
    low_row, top_row = _wall_row(m, job, FOOT_ROWS[0]), _wall_row(m, job, FOOT_ROWS[1])
    a0, r = _seam(m), m["wall"] + PROUD
    depth = K["FOOT_M"] / (job["height_m"] / (m["top"] - m["lo"]))
    span = 0.5 - DOOR_SKIP

    def column(part):
        return part / 0.5 * span if part <= 0.5 else 0.5 + DOOR_SKIP + (part - 0.5) / 0.5 * span
    bm = bmesh.new()
    bm.from_mesh(ob.data)
    uv = bm.loops.layers.uv.verify()
    grid = [[bm.verts.new((m["axis"][0] + r * math.cos(a0 + 2 * math.pi * i / sides),
                           m["axis"][1] + r * math.sin(a0 + 2 * math.pi * i / sides), m["lo"] - depth * j / rings))
             for i in range(sides)] for j in range(rings + 1)]
    made = []
    for j in range(rings):
        upper, lower = (top_row, low_row) if j % 2 == 0 else (low_row, top_row)
        for i in range(sides):
            k = (i + 1) % sides
            t0, t1 = i / sides, (i + 1) / sides
            u0 = column(t0) if t1 <= 0.5 or t0 > 0.5 else 0.5 + DOOR_SKIP   # past the door a face starts beyond its columns
            u1 = column(t1)
            f = bm.faces.new((grid[j + 1][i], grid[j + 1][k], grid[j][k], grid[j][i]))
            for corner, at in zip(f.loops, ((u0, lower), (u1, lower), (u1, upper), (u0, upper))):
                corner[uv].uv = at
            f.smooth = True
            made.append(f)
    bmesh.ops.triangulate(bm, faces=made)
    bm.normal_update()
    bm.to_mesh(ob.data)
    bm.free()


def _split_levels(ob, t, level, kinds, base):
    """Roof and wall as two materials named the way house_lods_import.gd reads them."""
    mats = []
    for name in ("hh_roof%d_%s" % (level, t), "hh_wall%d_%s" % (level, t)):
        mat = bpy.data.materials.get(name)
        if mat is None:
            mat = base.copy()
            mat.name = name
        mats.append(mat)
    ob.data.materials.clear()
    for mat in mats:
        ob.data.materials.append(mat)
    for p, kind in zip(ob.data.polygons, kinds):
        p.material_index = 0 if kind == 1 else 1


def round_build(t):
    """The first half, up to the baked pictures: the near level reduced, holed, unwrapped and baked,
    the far levels' outlines turned and the third baked onto the strip; then the pictures and the
    kinds of the atlas's triangles are saved for grade_atlas.py."""
    _scene()
    job, m = ROUND[t], _measured(t)
    high = bpy.data.objects[job["source"] + "_hd"]
    low, report = _shell_low(high, t + "_lod0", job["collapse"][0])
    report["holes"] = _cut_holes(low, m, job)
    _weld(low)
    _shade(low)
    _uv(low)
    _select(low)
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.select_all(action="SELECT")
    bpy.ops.uv.pack_islands(rotate=True, rotate_method="ANY", margin=HD_PACK, margin_method="ADD", shape_method="CONCAVE")
    bpy.ops.object.mode_set(mode="OBJECT")
    uv = low.data.uv_layers.active.data
    at = np.empty(len(uv) * 2, dtype=np.float32)
    uv.foreach_get("uv", at)
    at = at.reshape(-1, 2)
    at[:, 1] *= NEAR_V
    uv.foreach_set("uv", at.ravel())
    cage = _cage(low, HD_CAGE)
    _hd_material(low)
    for key in HD_PASSES:
        _hd_bake(low, high, cage, key, True, BAKE_MARGIN)
    cage.hide_set(True)
    third = _revolve(t, 2, low)
    cage = _cage(third, STRIP_CAGE)
    for key in HD_PASSES:
        _hd_bake(third, high, cage, key, False, STRIP_MARGIN)
    cage.hide_set(True)
    _revolve(t, 3, low)
    for node in low.data.materials[0].node_tree.nodes:
        if node.type == "TEX_IMAGE":
            node.image.filepath_raw = _work(t) + node.image.name + ".png"
            node.image.file_format = "PNG"
            node.image.save()
    rows, door = _strip_rows(m, job), m["door"]
    near = [(kind, [(round(uv[i].uv[0], 5), round(uv[i].uv[1], 5)) for i in p.loop_indices])
            for p, kind in zip(low.data.polygons, _kinds(low, m, job))]
    with open(_work(t) + t + "_kinds.json", "w") as f:
        json.dump({"near": near, "band": [rows[0.0], rows[job["outlines"][0][-1]]],
                   "strip": [[rows[zf], kind] for zf, kind in job["strip_kinds"]],
                   "door": [(door["half_deg"] + 1.0) / 360.0, _wall_row(m, job, door["z0"] - 0.03), _wall_row(m, job, door["z1"] + 0.01)]}, f)
    report.update({"tris": len(low.data.polygons), "door": door, "wall": round(m["wall"], 4)})
    return report


def round_finish(t):
    """The second half, on the atlas grade_atlas.py wrote: the lantern opened, the second level by
    collapse, posts and footings, roof and wall split on all four levels. Returns the kit's two
    audits: the near level against the shell, the second level against the near one."""
    _scene()
    dk = _dk()
    job, m = ROUND[t], _measured(t)
    low = bpy.data.objects[t + "_lod0"]
    base = low.data.materials[0]
    colour = base.node_tree.nodes["colour"].image
    colour.filepath = _work(t) + t + "_atlas.png"
    colour.source = "FILE"
    colour.reload()
    patch = _timber_patch(low, m)
    report = {"lids": _open_lantern(low, m, job["lantern"], patch, True)}
    cuts = (_z(m, job["lantern"][0]), _z(m, job["lantern"][1]))
    report["open_edges"] = _weld(low, lambda v: min(abs(v.co.z - cuts[0]), abs(v.co.z - cuts[1])) < CUT_WELD[0], CUT_WELD[1])
    _shade(low)
    shell = bpy.data.objects[low.name + "__shell"]
    shell.hide_set(False)
    report["audit_near"] = dk.audit_decimate(low, high=shell, budget=job["caps"][0])
    shell.hide_set(True)
    _drop(t + "_lod1")
    second = _copy(low, t + "_lod1")
    _select(second)
    if second.data.has_custom_normals:
        bpy.ops.mesh.customdata_custom_splitnormals_clear()
    dk.decimate(second, job["collapse"][1], max_step=0.5)
    _shade(second)
    report["audit_second"] = dk.audit_decimate(second, high=low, budget=job["caps"][1])
    for level, ob in ((0, low), (1, second)):
        _posts(ob, m, job, job["lantern"], patch)
        _shade(ob)
    third, fourth = bpy.data.objects[t + "_lod2"], bpy.data.objects[t + "_lod3"]
    _open_lantern(third, m, job["far_lantern"], patch, False)
    _posts(third, m, job, job["far_lantern"], patch)
    levels = (low, second, third, fourth)
    for ob, (rings, sides) in zip(levels, job["footings"]):
        _round_footing(ob, m, job, rings, sides)
    home = low.location.copy()
    for level, ob in enumerate(levels):                 # side by side for the look, beside the source
        _split_levels(ob, t, level, _kinds(ob, m, job), base)
        ob.location = home + Vector((1.25 * (level + 1), 0.0, 0.0))
    report["tris"] = [len(ob.data.polygons) for ob in levels]
    return report


def round_export(t):
    """The four levels as one mesh of eight surfaces, in metres, the door to -Y, the origin on the
    axis at the floor: assets/3D/buildings/<type>/<type>.glb without pictures (the scene's material
    holds them), and the measured size in houses.json and the table."""
    _scene()
    job, m = ROUND[t], _measured(t)
    _drop(t + "_export")
    parts = []
    for level in range(4):
        part = _copy(bpy.data.objects["%s_lod%d" % (t, level)], "%s_part%d" % (t, level))
        part.location = (0.0, 0.0, 0.0)
        part.hide_set(False)
        parts.append(part)
    near_tris = len(parts[0].data.polygons)
    bpy.ops.object.select_all(action="DESELECT")
    for part in parts:
        part.select_set(True)
    bpy.context.view_layer.objects.active = parts[0]
    bpy.ops.object.join()
    ob = parts[0]
    ob.name, ob.data.name = t + "_export", t
    scale = job["height_m"] / (m["top"] - m["lo"])
    turn = math.radians(270.0 - m["door"]["deg"])
    co = np.empty(len(ob.data.vertices) * 3, dtype=np.float64)
    ob.data.vertices.foreach_get("co", co)
    co = co.reshape(-1, 3)
    x, y = co[:, 0] - m["axis"][0], co[:, 1] - m["axis"][1]
    out = np.column_stack((x * math.cos(turn) - y * math.sin(turn), x * math.sin(turn) + y * math.cos(turn), co[:, 2] - m["lo"])) * scale
    ob.data.vertices.foreach_set("co", out.ravel())
    ob.data.update()
    if turn:                                   # the custom normals turn with the mesh
        _select(ob)
        nrm = np.empty(len(ob.data.loops) * 3, dtype=np.float32)
        ob.data.corner_normals.foreach_get("vector", nrm)
        nrm = nrm.reshape(-1, 3)
        ob.data.normals_split_custom_set([tuple(v) for v in np.column_stack((
            nrm[:, 0] * math.cos(turn) - nrm[:, 1] * math.sin(turn), nrm[:, 0] * math.sin(turn) + nrm[:, 1] * math.cos(turn), nrm[:, 2]))])
    _select(ob)
    os.makedirs(HOUSES + t, exist_ok=True)
    bpy.ops.export_scene.gltf(filepath=HOUSES + t + "/" + t + ".glb", export_format="GLB", use_selection=True, export_apply=True,
                              export_yup=True, export_image_format="NONE", export_tangents=False, export_normals=True,
                              export_texcoords=True)
    wide, deep, high = float(np.ptp(out[:, 0])), float(np.ptp(out[:, 1])), float(out[:, 2].max())
    K["record"](t, float(_rows()[t]["footprint_m"]), wide, deep, high, -float(out[:, 2].min()), near_tris, "tripo")
    ob.location = bpy.data.objects[t + "_lod0"].location + Vector((0.0, -30.0, 0.0))
    return {"type": t, "w": round(wide, 2), "d": round(deep, 2), "h": round(high, 2), "tris": near_tris,
            "surfaces": len(ob.data.materials), "all_tris": len(ob.data.polygons)}
