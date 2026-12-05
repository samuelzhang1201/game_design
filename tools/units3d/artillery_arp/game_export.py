"""Install build: the gun crew, one gunner and his gun (README beside this file).

Source (git-ignored, read only): assets/3D/model_wip/blender_output/units/artillery/gun_04_low.blend - the game-budget
gunner `Gunner_body` on the Auto-Rig Pro rig `rig`, the gun `Cannon` and the linstock (in `Tools`) on the armature
`cannon_rig`; every gunner clip is an action on `rig` naming its gun action in act["gun"]. Headless, nothing saved:

  Blender -b -y SOURCE.blend --python tools/units3d/artillery_arp/game_export.py -- ROOT [OUT.json]

Writes ROOT/assets/3D/units/artillery/: artillery.glb (armature `artillery_rig`, ONE skinned mesh `artillery`, one
material `artillery_atlas`) and artillery_artillery_atlas{,_mr,_n}.jpg. It is the commander's exporter
(tools/units3d/commander_arp/game_export.py: a constraint-free skeleton keyed from the source rigs' world poses, the
parts merged at the rest pose, one atlas) without a horse, a foot lock or dense keys:
- the skeleton is the gunner's deform bones (`head.x` named `head`) and the gun's `carriage`, `barrel`, four wheels and
  `linstock`, all under one still bone `base` at the piece's origin; `muzzle` and `vent` are the barrel's sockets
  (non-deform), where the game's fire and smoke are born;
- the rammer, the preview flames (`Fx`, bones `fx_*`) and everything in the collection `preview` stay behind;
- nothing is decimated or baked here: the source arrives at the game budget with its own baked maps (the work folder's
  g1..g5 scripts);
- the report carries, per shot clip, the frames of its events (the source action's "events") as shares of the clip.
"""
import json
import math
import os
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix

NAME = "artillery"
# game clip = source action. PIVOT_RIGHT / PIVOT_LEFT (owner 2026-12-05: a standing battery span as a board) are the turn in
# place, in the model's frame (the map turns the piece 90 degrees while one plays): pivot_clips.py beside this file.  After
# the first eight, so those keep their order.
GAME = ("MARCH", "GARRISON", "STANDBY", "ATTACK", "ATTACK_2", "ATTACK_3", "HIT", "DEATH", "PIVOT_RIGHT", "PIVOT_LEFT")
LOOPS = {"MARCH", "GARRISON", "STANDBY"}
REST = ("STANDBY", 0)
SEAM_FRAMES = 6
FPS = 30
GUNNER, CANNON, TOOLS = "Gunner_body", "Cannon", "Tools"
RENAME = {"head.x": "head"}
GUN_BONES = ("carriage", "barrel", "wheel_F.l", "wheel_F.r", "wheel_B.l", "wheel_B.r", "linstock")
SOCKETS = ("muzzle", "vent")
BASE = "base"
ATLAS = (4096, 2048)            # w, h
# (u0, v0, du, dv) of each part in the atlas, v up; each region is square in pixels: gunner 2048, cannon 1536, tools 512
REGION = {"gunner": (0.0, 0.0, 0.5, 1.0), "cannon": (0.5, 0.25, 0.375, 0.75), "tools": (0.875, 0.75, 0.125, 0.25)}
GAME_METAL = float(os.environ.get("ARTILLERY_GAME_METAL", "0.45"))   # as the infantry: near-pure metal mirrors the dark map and reads black
WHEEL_R = 0.1578                # the source's wheel: MARCH turns it once a cycle
MARCH_DOWN = {"left": 13, "right": 53}   # the frames a foot comes down in the source's MARCH (scripts/clips.py mk_march)


def use(name):
    """The gunner clip and its gun clip on the two rigs."""
    act = bpy.data.actions[name]
    ga = bpy.data.actions[act["gun"]]
    for o, a in ((bpy.data.objects["rig"], act), (bpy.data.objects["cannon_rig"], ga)):
        o.animation_data.action = a
        o.animation_data.action_slot = a.slots[0]
    return tuple(map(int, act.frame_range))


# ----------------------------------------------------------------- skeleton --

def _bones():
    """order (parents first), parent and (rig, source bone) of every game bone."""
    K, G = bpy.data.objects["rig"], bpy.data.objects["cannon_rig"]
    kk = [b.name for b in K.data.bones if b.use_deform]
    kname = {n: RENAME.get(n, n) for n in kk}

    def nearest(rig, keep, n):
        p = rig.data.bones[n].parent
        while p and p.name not in keep:
            p = p.parent
        return p.name if p else None

    par, src = {}, {}
    for n in kk:
        p = nearest(K, kk, n)
        par[kname[n]] = kname[p] if p else BASE
        src[kname[n]] = (K, n)
    # anatomical parents where ARP hangs a deform bone off a control: a pivot blends limbs by their locals, so every
    # joint is its parent's child (the commander's rider, same names)
    anat = {"spine_01.x": "root.x", "spine_02.x": "spine_01.x", "spine_03.x": "spine_02.x", "neck.x": "spine_03.x",
            "head": "neck.x", "root.x": BASE}
    for s in (".l", ".r"):
        anat.update({"thigh_twist" + s: "root.x", "thigh_stretch" + s: "thigh_twist" + s,
                     "leg_stretch" + s: "thigh_stretch" + s, "leg_twist" + s: "leg_stretch" + s,
                     "foot" + s: "leg_twist" + s, "toes_01" + s: "foot" + s, "shoulder" + s: "spine_03.x",
                     "c_arm_twist_offset" + s: "shoulder" + s, "arm_stretch" + s: "shoulder" + s,
                     "forearm_stretch" + s: "arm_stretch" + s, "forearm_twist" + s: "forearm_stretch" + s,
                     "hand" + s: "forearm_stretch" + s})
    missing = [n for n, p in anat.items() if n not in par or (p != BASE and p not in par)]
    assert not missing, missing
    par.update(anat)
    keep = list(GUN_BONES) + list(SOCKETS)
    for n in keep:
        assert n not in par, n
        p = nearest(G, keep, n)
        par[n] = p if p else BASE
        src[n] = (G, n)
    par[BASE] = None
    names = [BASE] + list(src)
    order, seen = [], set()

    def visit(n, trail=()):
        assert n not in trail, ("cycle", trail)
        if n in seen:
            return
        if par[n]:
            visit(par[n], trail + (n,))
        seen.add(n)
        order.append(n)
    for n in names:
        visit(n)
    assert [n for n in order if par[n] is None] == [BASE]
    return order, par, src


def _pose(order, src):
    """Every game bone's world matrix at the current frame (both rigs sit at identity)."""
    out = {BASE: Matrix.Identity(4)}
    for n in order:
        if n == BASE:
            continue
        rig, b = src[n]
        out[n] = rig.matrix_world @ rig.pose.bones[b].matrix
    return out


def _frame(f):
    scn = bpy.context.scene
    scn.frame_set(f)
    scn.frame_set(f)                 # ARP drivers lag one update


def _skeleton(order, par, rest, src):
    data = bpy.data.armatures.new(NAME + "_rig")
    rig = bpy.data.objects.new(NAME + "_rig", data)
    bpy.context.scene.collection.objects.link(rig)
    for o in bpy.context.selected_objects:
        o.select_set(False)
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="EDIT")
    for n in order:
        b = data.edit_bones.new(n)
        b.length = 0.2 if n == BASE else max(src[n][0].data.bones[src[n][1]].length, 0.02)
        b.matrix = rest[n]
        b.use_deform = n != BASE and n not in SOCKETS
    for n in order:
        if par[n]:
            data.edit_bones[n].parent = data.edit_bones[par[n]]
    bpy.ops.object.mode_set(mode="OBJECT")
    for pb in rig.pose.bones:
        pb.rotation_mode = "QUATERNION"
    return rig


# --------------------------------------------------------------------- mesh --

def _copy(name, new):
    o0 = bpy.data.objects[name]
    o = o0.copy()
    o.data = o0.data.copy()
    o.name = new
    bpy.context.scene.collection.objects.link(o)
    o.hide_set(False)
    o.hide_viewport = False
    return o


def _only(ob):
    for o in bpy.context.selected_objects:
        o.select_set(False)
    ob.select_set(True)
    bpy.context.view_layer.objects.active = ob


def _posed(ob, rename):
    """ob's armature applied at the current frame (rest = this pose), its groups renamed to game bones."""
    _only(ob)
    mods = [m for m in ob.modifiers if m.type == "ARMATURE"]
    assert len(mods) == 1, [m.name for m in ob.modifiers]
    bpy.ops.object.modifier_apply(modifier=mods[0].name)
    mw = ob.matrix_world.copy()
    ob.parent = None
    ob.data.transform(mw)
    ob.matrix_world = Matrix.Identity(4)
    for g in ob.vertex_groups:
        g.name = rename.get(g.name, g.name)
    return ob


def _region_uv(obj, part):
    u0, v0, du, dv = REGION[part]
    uv = obj.data.uv_layers.active.data
    co = np.zeros(len(uv) * 2)
    uv.foreach_get("uv", co)
    co = co.reshape(-1, 2)
    assert co.min() > -1e-3 and co.max() < 1 + 1e-3, (part, co.min(), co.max())
    co = np.c_[u0 + np.clip(co[:, 0], 0, 1) * du, v0 + np.clip(co[:, 1], 0, 1) * dv]
    uv.foreach_set("uv", co.ravel())
    obj.data.uv_layers.active.name = "UVMap"


def _srgb(c):
    return [x * 12.92 if x <= 0.0031308 else 1.055 * x ** (1 / 2.4) - 0.055 for x in c]


def _linstock(report):
    """The linstock alone (the rammer's faces dropped), its faces' UVs each on the flat swatch of its material: the
    tools' region is a 2 x 2 grid of swatches. Returns (object, {slot: (sRGB colour, rough, metal)})."""
    ob = _copy(TOOLS, "linstock_low")
    me = ob.data
    gi = {g.name: g.index for g in ob.vertex_groups}
    gone = [v.index for v in me.vertices if any(g.group == gi["rammer"] and g.weight > 0.5 for g in v.groups)]
    import bmesh
    bm = bmesh.new()
    bm.from_mesh(me)
    bm.verts.ensure_lookup_table()
    bmesh.ops.delete(bm, geom=[bm.verts[i] for i in gone], context="VERTS")
    bm.to_mesh(me)
    bm.free()
    ob.vertex_groups.remove(ob.vertex_groups["rammer"])
    swatch = {}
    for i, m in enumerate(me.materials):
        bsdf = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
        swatch[i] = (_srgb(bsdf.inputs["Base Color"].default_value[:3]), float(bsdf.inputs["Roughness"].default_value),
                     float(bsdf.inputs["Metallic"].default_value))
    assert len(swatch) <= 4, len(swatch)
    while me.uv_layers:
        me.uv_layers.remove(me.uv_layers[0])
    uvl = me.uv_layers.new(name="UVMap")
    for p in me.polygons:
        cx, cy = 0.25 + 0.5 * (p.material_index % 2), 0.25 + 0.5 * (p.material_index // 2)
        for li in p.loop_indices:
            uvl.data[li].uv = (cx, cy)
    me.calc_loop_triangles()
    report["linstock"] = {"tris": len(me.loop_triangles), "swatches": {me.materials[i].name: v for i, v in swatch.items()}}
    return ob, swatch


def _mesh(rig, report):
    """Gunner, gun and linstock posed at REST, merged into ONE mesh on the atlas."""
    gunner, cannon = _copy(GUNNER, "gunner_low"), _copy(CANNON, "cannon_low")
    tools, swatch = _linstock(report)
    _posed(gunner, RENAME)
    _posed(cannon, {})
    _posed(tools, {})
    for ob, part in ((gunner, "gunner"), (cannon, "cannon"), (tools, "tools")):
        _region_uv(ob, part)
    mat = bpy.data.materials.new(NAME + "_atlas")
    mat.use_nodes = True
    for ob in (gunner, cannon, tools):
        ob.data.materials.clear()
        ob.data.materials.append(mat)
        for p in ob.data.polygons:
            p.material_index = 0
    for o in bpy.context.selected_objects:
        o.select_set(False)
    for o in (gunner, cannon, tools):
        o.select_set(True)
    bpy.context.view_layer.objects.active = gunner
    bpy.ops.object.join()
    body = gunner
    body.name = NAME
    body.data.name = NAME
    for g in [g for g in body.vertex_groups if g.name not in rig.data.bones]:
        assert not any(gr.group == g.index and gr.weight > 1e-4 for v in body.data.vertices for gr in v.groups), g.name
        body.vertex_groups.remove(g)
    body.modifiers.clear()
    m = body.modifiers.new("Skin", "ARMATURE")
    m.object = rig
    body.parent = rig
    body.matrix_parent_inverse.identity()
    return body, mat, swatch


def _pixels(img, w, h):
    c = img.copy()
    c.scale(w, h)
    a = np.array(c.pixels[:], dtype=np.float32).reshape(h, w, 4)
    bpy.data.images.remove(c)
    return a


def _maps(name):
    """{albedo, mr, n: image} of a source object's material (by the socket each feeds)."""
    nt = bpy.data.objects[name].data.materials[0].node_tree
    out = {"albedo": None, "mr": None, "n": None}
    for n in nt.nodes:
        if n.type != "TEX_IMAGE" or not n.image:
            continue
        for l in n.outputs["Color"].links:
            if l.to_node.type == "BSDF_PRINCIPLED" and l.to_socket.name == "Base Color":
                out["albedo"] = n.image
            elif l.to_node.type == "SEPARATE_COLOR":
                assert {lk.to_socket.name for lk in l.to_node.outputs["Green"].links} == {"Roughness"}, name
                assert {lk.to_socket.name for lk in l.to_node.outputs["Blue"].links} == {"Metallic"}, name
                out["mr"] = n.image
            elif l.to_node.type == "NORMAL_MAP":
                out["n"] = n.image
    assert all(out.values()), (name, out)
    return out


def _atlases(mat, out_dir, swatch):
    W, H = ATLAS
    parts = {"gunner": _maps(GUNNER), "cannon": _maps(CANNON)}
    files = {}
    for kind in ("albedo", "mr", "n"):
        atlas = np.zeros((H, W, 4), np.float32)
        atlas[..., 3] = 1
        if kind == "n":
            atlas[..., :3] = (0.5, 0.5, 1.0)
        for part, maps in parts.items():
            u0, v0, du, dv = REGION[part]
            w, h = int(round(du * W)), int(round(dv * H))
            x, y = int(round(u0 * W)), int(round(v0 * H))
            atlas[y:y + h, x:x + w] = _pixels(maps[kind], w, h)
        u0, v0, du, dv = REGION["tools"]
        w, h = int(round(du * W)) // 2, int(round(dv * H)) // 2
        x, y = int(round(u0 * W)), int(round(v0 * H))
        for i, (rgb, rough, metal) in swatch.items():
            value = {"albedo": rgb, "mr": (0.0, rough, metal), "n": (0.5, 0.5, 1.0)}[kind]
            atlas[y + (i // 2) * h:y + (i // 2 + 1) * h, x + (i % 2) * w:x + (i % 2 + 1) * w, :3] = value
        if kind == "mr":
            atlas[..., 2] *= GAME_METAL
        name = NAME + "_atlas" + ("" if kind == "albedo" else "_" + kind)
        im = bpy.data.images.new(name, W, H, alpha=False)
        if kind != "albedo":
            im.colorspace_settings.name = "Non-Color"
        im.pixels.foreach_set(atlas.ravel())
        path = str(Path(out_dir) / (NAME + "_" + name + ".jpg"))
        im.filepath_raw = path
        im.file_format = "JPEG"
        bpy.context.scene.render.image_settings.quality = 92
        im.save(filepath=path, quality=92)
        im.pack()
        im.filepath_raw = name + ".jpg"
        files[kind] = im
    nt = mat.node_tree
    bsdf = next(n for n in nt.nodes if n.type == "BSDF_PRINCIPLED")
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = files["albedo"]
    nt.links.new(t.outputs["Color"], bsdf.inputs["Base Color"])
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = files["mr"]
    sep = nt.nodes.new("ShaderNodeSeparateColor")
    nt.links.new(t.outputs["Color"], sep.inputs["Color"])
    nt.links.new(sep.outputs["Green"], bsdf.inputs["Roughness"])
    nt.links.new(sep.outputs["Blue"], bsdf.inputs["Metallic"])
    t = nt.nodes.new("ShaderNodeTexImage"); t.image = files["n"]
    nm = nt.nodes.new("ShaderNodeNormalMap")
    nt.links.new(t.outputs["Color"], nm.inputs["Color"])
    nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
    return {k: str(Path(out_dir) / (NAME + "_" + v.name + ".jpg")) for k, v in files.items()}


# -------------------------------------------------------------------- clips --

def _poses(order, src, clip):
    """The clip's poses, one per frame from its first. A loop's last frame is its first pose again (the source's loops
    are keyed 0..N with N = 0); what residual there is is spread over the last SEAM_FRAMES."""
    f0, f1 = use(clip)
    poses = []
    for f in range(f0, f1 + 1):
        _frame(f)
        poses.append(_pose(order, src))
    info = {"source_frames": [f0, f1], "loop": clip in LOOPS, "frames": len(poses)}
    if clip in LOOPS:
        def gap(a, b):
            return max((a[n].translation - b[n].translation).length for n in a)
        last_first = gap(poses[-1], poses[0])
        step = float(np.median([gap(poses[i], poses[i + 1]) for i in range(len(poses) - 1)]))
        info["seam_last_to_first_m"] = round(last_first, 6)
        assert last_first <= max(0.25 * step, 1e-4), (clip, last_first, step)
        n = len(poses)
        fix = {b: poses[0][b] @ poses[-1][b].inverted() for b in poses[0]}
        for k in range(SEAM_FRAMES):
            i = n - SEAM_FRAMES + k
            w = (k + 1) / SEAM_FRAMES
            poses[i] = {b: Matrix.Identity(4).lerp(fix[b], w) @ m for b, m in poses[i].items()}
    ev = bpy.data.actions[clip].get("events")
    if ev is not None:
        last = len(poses) - 1
        info["events"] = {k: {"frame": int(v) - f0, "share": round((int(v) - f0) / last, 4)} for k, v in ev.to_dict().items()}
    return poses, info


def _key(rig, par, poses, game):
    """One action `game` keyed from frame 0, every bone, a key a frame (fcurves written whole, LINEAR)."""
    rig.animation_data_create()
    act = bpy.data.actions.new(game)
    rig.animation_data.action = act
    n = len(poses)
    for pb in rig.pose.bones:
        name = pb.name
        rest = pb.bone.matrix_local
        p = par[name]
        rel = (pb.parent.bone.matrix_local.inverted() @ rest) if p else rest
        loc, rot, scl = [], [], []
        prev = None
        for pose in poses:
            local = pose[p].inverted() @ pose[name] if p else pose[name]
            basis = rel.inverted() @ local
            l, q, s = basis.decompose()
            if prev is not None and prev.dot(q) < 0:
                q.negate()
            prev = q
            loc.append(l); rot.append(q); scl.append(s)
        for path, vals, width in (("location", loc, 3), ("rotation_quaternion", rot, 4), ("scale", scl, 3)):
            for i in range(width):
                fc = act.fcurve_ensure_for_datablock(rig, 'pose.bones["%s"].%s' % (name, path), index=i,
                                                     group_name=name)
                fc.keyframe_points.add(n)
                co = np.empty(2 * n)
                co[0::2] = np.arange(n)
                co[1::2] = [v[i] for v in vals]
                fc.keyframe_points.foreach_set("co", co)
                fc.keyframe_points[0].interpolation = "LINEAR"
                lin = np.zeros(n, dtype=np.int32)
                fc.keyframe_points.foreach_get("interpolation", lin)
                fc.keyframe_points.foreach_set("interpolation", np.full(n, lin[0], dtype=np.int32))
                fc.update()
    track = rig.animation_data.nla_tracks.new()
    track.name = game
    strip = track.strips.new(game, 0, act)
    strip.action_slot = act.slots[0]
    rig.animation_data.action = None


def install(root):
    out = Path(root) / "assets/3D/units" / NAME
    out.mkdir(parents=True, exist_ok=True)
    scn = bpy.context.scene
    assert scn.render.fps == FPS and scn.render.fps_base == 1.0, (scn.render.fps, scn.render.fps_base)
    for n in ("rig", "cannon_rig"):
        bpy.data.objects[n].data.pose_position = "POSE"
    report = {}
    order, par, src = _bones()
    use(REST[0]); _frame(REST[1]); bpy.context.view_layer.update()
    rest = _pose(order, src)
    rig = _skeleton(order, par, rest, src)
    use(REST[0]); _frame(REST[1]); bpy.context.view_layer.update()
    body, mat, swatch = _mesh(rig, report)
    report["files"] = _atlases(mat, out, swatch)
    report["clips"] = {}
    for game in GAME:
        poses, info = _poses(order, src, game)
        _key(rig, par, poses, game)
        report["clips"][game] = info
    n = report["clips"]["MARCH"]["frames"] - 1
    report["march"] = {"stride_m": round(2 * math.pi * WHEEL_R, 4), "frames": n,
                       "steps": [round(MARCH_DOWN["left"] / n, 4), round(MARCH_DOWN["right"] / n, 4)],
                       "note": "in place; one wheel turn a cycle"}
    rig.rotation_euler.z = math.pi           # Blender -Y -> glTF +Z; the game's figures face -Z
    bpy.context.view_layer.update()
    for o in bpy.context.selected_objects:
        o.select_set(False)
    rig.select_set(True); body.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.export_scene.gltf(filepath=str(out / (NAME + ".glb")), export_format="GLB", use_selection=True,
                              export_yup=True, export_skins=True, export_animations=True,
                              export_animation_mode="NLA_TRACKS", export_force_sampling=True, export_def_bones=False,
                              export_optimize_animation_size=False, export_image_format="JPEG", export_jpeg_quality=92)
    me = body.data
    me.calc_loop_triangles()
    lo = min(v.co.z for v in me.vertices); hi = max(v.co.z for v in me.vertices)
    gi = {g.index: g.name for g in body.vertex_groups}
    loose = sum(1 for v in me.vertices if not any(g.weight > 0 for g in v.groups))
    report.update(tris=len(me.loop_triangles), verts=len(me.vertices), bones=len(rig.data.bones), unweighted=loose,
                  groups=len(gi), height_m=round(hi - lo, 3), sockets=list(SOCKETS),
                  bone_parents={n: par[n] for n in order if n in (BASE,) + GUN_BONES + SOCKETS + ("root.x",)})
    return report


if __name__ == "__main__":
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    result = install(argv[0])
    text = json.dumps(result, indent=1, default=str)
    if len(argv) > 1:
        Path(argv[1]).write_text(text)
    print("ARTILLERY_EXPORT", text[:6000])
