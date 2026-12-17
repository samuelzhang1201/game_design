"""Author the king's HIT in Blender and append it to the shipped royal.glb, nothing else.

exec() this in Blender, then hit("…/royal.glb", "…/royal_hit.blend").  The king is struck by arrows only (he never joins
the mixed fight), and the map moves no struck figure, so the clip is the whole reaction: he is thrown back in the saddle,
his sword arm flung out, then bends forward over the pain and sits up; the horse throws its head up and lifts its left
fore. Nothing under the king's waist moves but that leg: the mesh is one fused skin whose saddle follows his hips, and the
other three hooves must stay where they stand.

The shipped model is the source (its .blend is gone), and a glTF import turns every bone's axes. So the clip is keyed on the
imported rig over GARRISON's first pose, read back as world poses, and turned into the shipped nodes' own locals by each
bone's constant offset, measured on GARRISON and checked on DEATH (OFFSET_TOL)."""
import importlib.util
import math

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector

LAST = 36          # frames 0..LAST at 30 a second
OFFSET_TOL = 1e-3
# (frame, degrees) about the world axes of a rider facing +Y: back + is thrown back, out + is to his right
BACK = ((0, 0), (2, 3), (6, 40), (10, 44), (16, 12), (21, -30), (27, -19), (36, 0))
OUT = ((0, 0), (6, 9), (11, 11), (20, 2), (36, 0))
TOSS = ((0, 0), (4, 2), (9, 34), (14, 37), (21, 10), (28, -4), (36, 0))
FLING = ((0, 0), (2, 0), (8, 46), (13, 50), (22, 14), (29, 0), (36, 0))
LIFT = ((0, 0), (5, 0), (10, 1), (14, 0.9), (19, 0), (36, 0))
# bone: (track, share, axis, frames it lags)
MOVES = (("R_Spine", BACK, 0.45, "x", 0), ("R_Spine", OUT, 0.5, "y", 0), ("R_Chest", BACK, 0.4, "x", 0.8), ("R_Chest", OUT, 0.5, "y", 0.8),
         ("R_Neck", BACK, 0.15, "x", 2), ("head", BACK, 0.35, "x", 2.8),
         ("R_UpperArm.R", FLING, 0.8, "y", 0.5), ("R_UpperArm.R", FLING, 0.25, "x", 0.5), ("R_Forearm.R", FLING, 0.45, "y", 1.5),
         ("R_Hand.R", FLING, 0.2, "y", 2.5),
         ("Neck1", TOSS, 0.5, "x", 0), ("Neck2", TOSS, 0.5, "x", 0.8), ("head_h", TOSS, -0.35, "x", 1.6),
         ("FrontUpperArm.L", LIFT, 24, "x", 0), ("FrontForearm.L", LIFT, -62, "x", 0.6), ("FrontCannon.L", LIFT, -30, "x", 1.2),
         ("Tail1", TOSS, -0.5, "x", 2), ("Tail3", TOSS, -0.35, "x", 4))
REIN = ("R_UpperArm.L", "R_Forearm.L", "R_Hand.L")                     # the rein hand stays on the reins


def _load(path, name):
    spec = importlib.util.spec_from_file_location(name, path)
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


def _show(rig, act, frame):
    rig.animation_data.action = act
    rig.animation_data.action_slot = act.slots[0]
    bpy.context.scene.frame_set(frame)


def _node_globals(gl, binary, accessor, clip, frame):
    """The shipped nodes' global matrices on key `frame` of `clip` (a channel is keyed on
    every frame, or is constant on two keys)."""
    loc = {}
    anim = next(a for a in gl["animations"] if a["name"] == clip)
    for ch in anim["channels"]:
        keys = accessor(gl, binary, anim["samplers"][ch["sampler"]]["output"])
        loc.setdefault(ch["target"]["node"], {})[ch["target"]["path"]] = keys[min(frame, len(keys) - 1)]
    parent = {c: i for i, n in enumerate(gl["nodes"]) for c in n.get("children", [])}
    out = {}

    def at(i):
        if i not in out:
            n, l = gl["nodes"][i], loc.get(i, {})
            q = l.get("rotation", n.get("rotation", (0, 0, 0, 1)))
            m = Matrix.LocRotScale(Vector(l.get("translation", n.get("translation", (0, 0, 0)))),
                                   Quaternion((q[3], q[0], q[1], q[2])), Vector(l.get("scale", n.get("scale", (1, 1, 1)))))
            out[i] = (at(parent[i]) @ m) if i in parent else m
        return out[i]
    for i in range(len(gl["nodes"])):
        at(i)
    return out, parent


def hit(glb, blend, tools):
    kit = _load(tools + "/soldier_arp/hit_clips.py", "hit_clips")
    death = _load(tools + "/royal_install/death_transplant.py", "death_transplant")
    raw = open(glb, "rb").read()
    gl, binary = death.read(raw)
    assert not any(a["name"] == "HIT" for a in gl["animations"]), "royal.glb already has HIT"
    bpy.ops.wm.read_homefile(use_empty=True)
    sc = bpy.context.scene
    sc.render.fps = 30
    win = bpy.context.window_manager.windows[0]
    area = next(a for a in win.screen.areas if a.type == "VIEW_3D")
    with bpy.context.temp_override(window=win, screen=win.screen, area=area, region=next(r for r in area.regions if r.type == "WINDOW"),
                                   scene=sc, view_layer=bpy.context.view_layer):
        bpy.ops.import_scene.gltf(filepath=glb)
    rig = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    rig.name = "rig"
    W, pb = rig.matrix_world.copy(), rig.pose.bones
    Wi, up = W.inverted(), Matrix.Rotation(math.radians(90), 4, "X")      # glTF is Y up
    node = {n.get("name"): i for i, n in enumerate(gl["nodes"])}
    bones = [b.name for b in pb]
    off = {}
    worst = 0.0
    for clip, frame in (("GARRISON", 0), ("DEATH", 20)):
        _show(rig, bpy.data.actions[clip], frame)
        world, parent = _node_globals(gl, binary, death.accessor, clip, frame)
        for b in bones:
            o = (W @ pb[b].matrix).inverted() @ (up @ world[node[b]])
            if clip == "GARRISON":
                off[b] = o
            else:
                worst = max(worst, max(abs(o[i][j] - off[b][i][j]) for i in range(4) for j in range(4)))
    assert worst < OFFSET_TOL, f"a bone's offset is not constant ({worst})"

    guard = bpy.data.actions["GARRISON"]
    act = guard.copy()
    act.name, act.use_fake_user = "HIT", True
    for fc in kit.curves(act):
        v = fc.evaluate(0)
        fc.keyframe_points.clear()
        for f in (0, LAST):
            fc.keyframe_points.insert(f, v)
    _show(rig, act, 0)
    vl = bpy.context.view_layer
    pose0 = {b: W @ pb[b].matrix for b in bones}
    basis0 = {b: pb[b].matrix_basis.copy() for b in bones}

    def turn(name, R):
        M = W @ pb[name].matrix
        N = (R.to_matrix() @ M.to_3x3()).to_4x4()
        N.translation = M.translation
        pb[name].matrix = Wi @ N
        vl.update()

    for f in range(LAST + 1):
        sc.frame_set(f)
        for b in bones:                                # from the guard each time: the keys so far would be read here
            pb[b].matrix_basis = basis0[b]
        vl.update()
        for name, track, share, axis, lag in MOVES:
            turn(name, Quaternion((1, 0, 0) if axis == "x" else (0, 1, 0), math.radians(kit.ease(track, max(f - lag, 0)) * share)))
        u, l, h = REIN
        H, A = (W @ pb[u].matrix).translation, pose0[h].translation
        K = kit.knee(H, pose0[l].translation, pose0[u].translation, A, A)
        turn(u, ((W @ pb[l].matrix).translation - H).rotation_difference(K - H))
        k = (W @ pb[l].matrix).translation
        turn(l, ((W @ pb[h].matrix).translation - k).rotation_difference(A - k))
        turn(h, pose0[h].to_quaternion() @ (W @ pb[h].matrix).to_quaternion().inverted())
        for b in {m[0] for m in MOVES} | set(REIN):
            pb[b].keyframe_insert("rotation_quaternion", frame=f, group=b)

    # the shipped nodes' locals, frame by frame
    src = next(a for a in gl["animations"] if a["name"] == "GARRISON")
    vals = {(c["target"]["node"], c["target"]["path"]): [] for c in src["channels"]}
    world0, parent = _node_globals(gl, binary, death.accessor, "GARRISON", 0)
    named = {node[b]: b for b in bones}
    for f in range(LAST + 1):
        sc.frame_set(f)
        now = {i: (up.inverted() @ (W @ pb[named[i]].matrix @ off[named[i]])) if i in named else world0[i] for i in world0}
        for i in {n for n, _p in vals}:
            t, q, s = (now[parent[i]].inverted() @ now[i]).decompose() if i in parent else now[i].decompose()
            for path, v in (("translation", tuple(t)), ("rotation", (q.x, q.y, q.z, q.w)), ("scale", tuple(s))):
                if (i, path) in vals:
                    last = vals[(i, path)][-1] if vals[(i, path)] else None
                    if path == "rotation" and last and sum(a * b for a, b in zip(last, v)) < 0:
                        v = tuple(-x for x in v)
                    vals[(i, path)].append(v)
    like = gl["accessors"]
    s0 = src["samplers"][0]
    anim = {"name": "HIT", "channels": [], "samplers": []}
    time = death._append(gl, binary, np.arange(LAST + 1, dtype="<f4").reshape(-1, 1) / 30, like[s0["input"]])
    for c in src["channels"]:
        key = (c["target"]["node"], c["target"]["path"])
        out = death._append(gl, binary, np.array(vals[key], "<f4"), like[src["samplers"][c["sampler"]]["output"]])
        anim["samplers"].append({"input": time, "output": out, "interpolation": "LINEAR"})
        anim["channels"].append({"sampler": len(anim["samplers"]) - 1, "target": dict(c["target"])})
    gl["animations"].append(anim)
    gl["buffers"][0]["byteLength"] = len(binary)
    open(glb, "wb").write(death.write(gl, binary))
    bpy.ops.wm.save_as_mainfile(filepath=blend)
    return {"clip": "HIT", "frames": LAST + 1, "offset_err": worst}
