"""The duel champion's helm crest (BATTLE_PARLEY.md 6: "crest, surcoat and horse cloth in his house's or realm's
arms"), built on the cavalry source beside the knight: a torse (the twisted wreath of c. 1450, six links in two
tinctures, the dye and silver) round the armet's crown, and a panache of five rigid ostrich plumes rising from inside
it and sweeping back, all of it on the knight's `head.x` alone (rigid). Object `Crest`, its own material on the
512 px image `crest_tex` painted here: the dye half in the trapper's red, so tools/units3d/helpers/cloth_mask.py masks
it with the cavalry's own recipe and Map3DUnitDress paints it in the realm's colour, and the silver half left bare.
game_export.py exports it as the second mesh `cavalry_crest` in REGION["crest"]; scenes/models/units/cavalry.tscn
hides it and Map3DDuelShow shows it on its two champions.

exec() this in Blender with rider_clips.blend open and `__file__` set to this file's path, then:
    build()      # (re)makes `Crest` and `crest_tex`; returns its numbers
    gates()      # the crest against the knight, the spear and the horse over every shipped clip
Built in REST (STANDBY's first frame, the export's rest), carried back to the bind pose through the head bone."""
import math
from pathlib import Path

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Vector
from mathutils.bvhtree import BVHTree

_X = {"__name__": "cavalry_export", "__file__": str(Path(__file__).resolve().parent / "game_export.py")}
exec(open(_X["__file__"]).read(), _X)   # REST, GAME, use, _frame
HEAD = "head.x"
TORSE = dict(z_front=2.428, z_back=2.452, centre_y=0.09, tube_m=0.017, links=6, pinch=0.30, rings=48, sides=8,
             embed=0.55)   # embed: the share of the tube's radius sunk into the helm, so no gap shows
PLUME = dict(count=5, spread_m=0.030, rings=10, sides=6, width_m=0.060, thick_m=0.044)
# a plume's centre line (x scaled by its place in the fan, y back, z up), from inside the torse up and back
PATH = ((0.0, 0.08, 2.46), (0.4, 0.08, 2.56), (1.0, 0.11, 2.65), (1.5, 0.18, 2.70), (1.9, 0.26, 2.69),
        (2.2, 0.31, 2.63))
DYE = (120, 34, 38)      # the trapper's dye: its shaded mean is the cavalry atlas's masked median, sRGB 0..255
SILVER = (196, 196, 202)
TEX = 512


def _knight_bvh():
    kb = bpy.data.objects[_X["KNIGHT"]]
    ev = kb.evaluated_get(bpy.context.evaluated_depsgraph_get())
    me = ev.to_mesh()
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.transform(kb.matrix_world)
    ev.to_mesh_clear()
    return BVHTree.FromBMesh(bm)


def _head_deform():
    """World matrix carrying a bind-pose point on the head to where REST puts it."""
    rig = bpy.data.objects["rig"]
    pb = rig.pose.bones[HEAD]
    return rig.matrix_world @ pb.matrix @ pb.bone.matrix_local.inverted() @ rig.matrix_world.inverted()


def _torse_line(bvh):
    """The torse's centre line: round the helm at its crown, each point the tube's radius less the embed off the
    surface, the surface's radius max-filtered and smoothed so the comb and dents never kink it."""
    t = TORSE
    n = t["rings"]
    radius, height = [], []
    for i in range(n):
        th = 2 * math.pi * i / n
        d = Vector((math.sin(th), -math.cos(th), 0.0))       # i = 0 at the front (-Y)
        z = t["z_front"] + (t["z_back"] - t["z_front"]) * (1 - math.cos(th)) / 2
        c = Vector((0.0, t["centre_y"], z))
        hit = bvh.ray_cast(c + d * 0.5, -d, 0.5)
        assert hit[0] is not None, i
        radius.append((hit[0] - c).length)
        height.append(z)
    r = np.array(radius)
    r = np.max([np.roll(r, k) for k in range(-2, 3)], axis=0)
    r = np.mean([np.roll(r, k) for k in range(-2, 3)], axis=0)
    out = []
    for i in range(n):
        th = 2 * math.pi * i / n
        d = Vector((math.sin(th), -math.cos(th), 0.0))
        out.append(Vector((0.0, t["centre_y"], height[i])) + d * (r[i] + t["tube_m"] * (1 - t["embed"])))
    return out


def _tube(bm, uv, line, radius, sides, closed, u_of, twist=0.0, flat=1.0):
    """A tube along `line` (radius(i) per ring, `flat` the cross-section's thickness over its width); each face's
    UV from u_of(i) (its texel column, v round the tube). Returns its rings of verts."""
    n = len(line)
    rings = []
    up = Vector((0, 0, 1))
    for i, p in enumerate(line):
        a = line[(i + 1) % n] if closed or i + 1 < n else p + (p - line[i - 1])
        b = line[i - 1] if closed or i > 0 else p - (line[1] - p)
        tan = (a - b).normalized()
        side = tan.cross(up).normalized()
        if side.length < 0.5:
            side = Vector((1, 0, 0))
        nrm = side.cross(tan).normalized()
        ring = []
        for k in range(sides):
            ang = 2 * math.pi * k / sides + twist * i
            ring.append(bm.verts.new(p + radius(i) * (math.cos(ang) * side + flat * math.sin(ang) * nrm)))
        rings.append(ring)
    last = n if closed else n - 1
    for i in range(last):
        r0, r1 = rings[i], rings[(i + 1) % n]
        u0, u1 = u_of(i)
        for k in range(sides):
            f = bm.faces.new((r0[k], r0[(k + 1) % sides], r1[(k + 1) % sides], r1[k]))
            for loop, (u, v) in zip(f.loops, ((u0, k / sides), (u0, (k + 1) / sides), (u1, (k + 1) / sides),
                                              (u1, k / sides))):
                loop[uv].uv = (u, 0.08 + 0.84 * v)
    return rings


def _cap(bm, uv, ring, centre, u):
    c = bm.verts.new(centre)
    for k in range(len(ring)):
        f = bm.faces.new((ring[k], ring[(k + 1) % len(ring)], c))
        for loop in f.loops:
            loop[uv].uv = (u, 0.5)


def _texture():
    """crest_tex: the left half the dye (darker toward each link's pinch and a plume's root, the barbs as fine
    vertical streaks), the right half silver; v round the tube."""
    img = bpy.data.images.get("crest_tex") or bpy.data.images.new("crest_tex", TEX, TEX, alpha=False)
    y, x = np.mgrid[0:TEX, 0:TEX] / TEX
    rng = np.random.default_rng(1450)
    streak = 0.88 + 0.12 * rng.random(TEX)[None, :].repeat(TEX, 0)
    round_ = 0.78 + 0.22 * np.sin(np.pi * np.clip((y - 0.08) / 0.84, 0, 1))
    shade = np.where(x < 0.5, 0.80 + 0.20 * np.sin(np.pi * (x / 0.5)), 0.80 + 0.20 * np.sin(np.pi * ((x - 0.5) / 0.5)))
    k = (streak * round_ * shade)[..., None]
    col = np.where((x < 0.5)[..., None], np.array(DYE) / 255.0, np.array(SILVER) / 255.0) * k
    px = np.dstack([col, np.ones((TEX, TEX))]).astype(np.float32)   # a byte image's pixels are its sRGB values
    img.pixels.foreach_set(px.ravel())
    img.pack()
    return img


def _material(img):
    mat = bpy.data.materials.get("crest_mat") or bpy.data.materials.new("crest_mat")
    mat.use_nodes = True
    nt = mat.node_tree
    for n in list(nt.nodes):
        if n.type == "TEX_IMAGE":
            nt.nodes.remove(n)
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    bsdf.inputs["Roughness"].default_value = 0.85
    bsdf.inputs["Metallic"].default_value = 0.0
    t = nt.nodes.new("ShaderNodeTexImage")
    t.image = img
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    return mat


def build():
    _X["use"](_X["REST"][0])
    _X["_frame"](_X["REST"][1])
    bpy.context.view_layer.update()
    bvh = _knight_bvh()
    bm = bmesh.new()
    uv = bm.loops.layers.uv.new("UVMap")
    t = TORSE
    line = _torse_line(bvh)
    per = t["rings"] // t["links"]

    def link_r(i):                      # each link swells to its middle and pinches where the next begins
        s = (i % per) / per
        return t["tube_m"] * (1 - t["pinch"] + t["pinch"] * math.sin(math.pi * s))

    def link_u(i):                      # the links alternate: dye, silver, dye...
        half = 0.0 if (i // per) % 2 == 0 else 0.5
        return half + 0.06 + 0.38 * (i % per) / per, half + 0.06 + 0.38 * ((i % per) + 1) / per

    _tube(bm, uv, line, link_r, t["sides"], True, link_u, twist=2 * math.pi / per / t["sides"] * 2)
    p = PLUME
    for j in range(p["count"]):
        f = (j - (p["count"] - 1) / 2) / ((p["count"] - 1) / 2)          # -1 .. 1 across the fan
        pts = [Vector((f * p["spread_m"] * s, y + 0.02 * abs(f), z - 0.035 * abs(f) * s)) for s, y, z in PATH]
        dense = []
        for i in range(p["rings"]):     # Catmull-Rom through the path's points
            q = i / (p["rings"] - 1) * (len(pts) - 1)
            a = min(int(q), len(pts) - 2)
            u = q - a
            P = [pts[max(a - 1, 0)], pts[a], pts[a + 1], pts[min(a + 2, len(pts) - 1)]]
            dense.append(0.5 * (2 * P[1] + (-P[0] + P[2]) * u + (2 * P[0] - 5 * P[1] + 4 * P[2] - P[3]) * u * u
                                + (-P[0] + 3 * P[1] - 3 * P[2] + P[3]) * u ** 3))
        w = p["width_m"] * (1 - 0.18 * abs(f))
        prof = lambda i, w=w: w / 2 * (0.45 + 0.55 * math.sin(math.pi * min(0.15 + i / (p["rings"] - 1), 0.97)))
        rings = _tube(bm, uv, dense, prof, p["sides"], False,
                      lambda i: (0.06 + 0.38 * i / (p["rings"] - 1), 0.06 + 0.38 * (i + 1) / (p["rings"] - 1)),
                      flat=p["thick_m"] / p["width_m"])
        _cap(bm, uv, rings[-1], dense[-1] + (dense[-1] - dense[-2]).normalized() * 0.012, 0.44)
        _cap(bm, uv, rings[0], dense[0] - (dense[1] - dense[0]).normalized() * 0.006, 0.06)
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    kb = bpy.data.objects[_X["KNIGHT"]]
    bm.transform(kb.matrix_world.inverted() @ _head_deform().inverted())    # REST world -> the knight's bind space
    old = bpy.data.objects.get("Crest")
    if old:
        bpy.data.objects.remove(old)
    me = bpy.data.meshes.new("Crest")
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    ob = bpy.data.objects.new("Crest", me)
    kb.users_collection[0].objects.link(ob)
    ob.parent = kb.parent
    ob.matrix_world = kb.matrix_world.copy()
    ob.vertex_groups.new(name=HEAD).add(range(len(me.vertices)), 1.0, "REPLACE")
    m = ob.modifiers.new("Armature", "ARMATURE")
    m.object = bpy.data.objects["rig"]
    me.materials.append(_material(_texture()))
    me.calc_loop_triangles()
    return {"tris": len(me.loop_triangles), "verts": len(me.vertices)}


def _world(name):
    ob = bpy.data.objects[name]
    ev = ob.evaluated_get(bpy.context.evaluated_depsgraph_get())
    me = ev.to_mesh()
    pts = np.array([tuple(ob.matrix_world @ v.co) for v in me.vertices])
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.transform(ob.matrix_world)
    ev.to_mesh_clear()
    return pts, BVHTree.FromBMesh(bm)


def gates(step=2):
    """Measures, and asserts no limit: per shipped clip but the PIVOT ones, every `step` frames, the crest's
    nearest approach to the spear and to the horse (`spear_m`, `horse_m`, m); and in REST only, how many crest
    vertices sink into the knight deeper than the torse's embed (`rest_sunk_verts`). The ground and any gap
    under the torse are not measured."""
    out = {}
    for game, src in _X["GAME"].items():
        if game.startswith("PIVOT"):
            continue
        act = bpy.data.actions[src]
        lo, hi = (int(v) for v in act.frame_range)
        spear, horse = 9.0, 9.0
        _X["use"](src)
        for f in range(lo, hi + 1, step):
            _X["_frame"](f)
            bpy.context.view_layer.update()
            crest, _ = _world("Crest")
            _, sb = _world(_X["SPEAR"])
            _, hb = _world(_X["HORSE"])
            for p in crest[::3]:
                q = sb.find_nearest(Vector(p))
                spear = min(spear, q[3])
                q = hb.find_nearest(Vector(p))
                horse = min(horse, q[3])
        out[game] = {"spear_m": round(spear, 3), "horse_m": round(horse, 3)}
    _X["use"](_X["REST"][0])
    _X["_frame"](_X["REST"][1])
    bpy.context.view_layer.update()
    crest, _ = _world("Crest")
    _, kb = _world(_X["KNIGHT"])
    deep = 0
    for p in crest:
        q = kb.find_nearest(Vector(p))
        if q[0] is not None and (Vector(p) - q[0]).dot(q[1]) < -TORSE["tube_m"] * TORSE["embed"] - 0.004:
            deep += 1
    out["rest_sunk_verts"] = deep
    return out
