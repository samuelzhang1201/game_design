"""The foot soldiers' authored hit reactions, laid over their own captured motion on the Auto-Rig Pro source.

exec() this in Blender with a foot source open (README beside this file), then:
    author("fold", "HIT_2", "HIT_2")     # struck in the body: doubled over, two short steps back and forward again
    author("wrench", "HIT", "IDLE")      # struck from his left: thrown over to his right, the right foot out to catch him
The archer's guard is not an action of his own: the first pose of his captured HIT_2, on AIM's footprints (his GARRISON):
    author("fold", "HIT", "HIT", "HIT_2", "AIM")
    author("wrench", "HIT_3", "HIT_2", "HIT_2", "AIM", ((1, 17), (38, 22)))
author(shape, clip, base) writes action `clip`; the captured clip it replaces is kept once as `<clip>_mocap`, and a base of
the same name is read from that copy, so a second run builds from the capture again.

The map moves no struck figure (map3d_duel_melee.gd): what a blow does is in the clip. So the ground a clip gives is
stepped and stepped back, a foot on the ground does not move at all (two-bone IK on the FK leg controls, from the
guard's own footprints), and the clip starts and ends in the guard (IDLE's first pose). 30 frames a second; the blow
lands on frame CONTACT, so a clip's `contact` share in army_art.csv is (CONTACT - 1) / (LAST - 1)."""
import math
import bpy
from mathutils import Matrix, Quaternion, Vector

CONTACT, LAST = 3, 38
SIDES = (".l", ".r")
SLACK = 0.004      # metres a leg stays short of straight
# The body: each channel (frame, value) keys. Degrees about world axes of a figure facing -Y (pitch + forward, lean + to
# his right, turn + to his right); move in metres at the infantry's hip height (right, back, down). Trunk parts lag.
SHAPES = {
    "fold": {
        "pitch": ((1, 0), (3, 3), (7, 24), (11, 27), (17, 19), (25, 5), (31, -4), (38, 0)),
        "lean": ((1, 0), (7, 5), (14, 7), (26, 0), (38, 0)),
        "turn": ((1, 0), (3, -3), (8, 10), (16, 6), (28, 0), (38, 0)),
        "right": ((1, 0), (9, 0.03), (18, 0.02), (32, 0), (38, 0)),
        "back": ((1, 0), (3, 0.03), (8, 0.17), (13, 0.20), (19, 0.16), (30, 0.01), (38, 0)),
        "down": ((1, 0), (4, 0.01), (10, 0.09), (16, 0.07), (27, 0.01), (38, 0)),
        "arm.l": (-1.35, 16, 0), "arm.r": (-0.6, 10, 0),       # share of the pitch taken back, degrees out, degrees back
        "steps": ((".r", 4, 9, 0, 0.21, 0.10), (".l", 9, 14, 0, 0.18, 0.07),
                  (".l", 19, 25, 0, 0, 0.08), (".r", 25, 31, 0, 0, 0.09)),
        "base": ((1, 1), (3, 3), (11, 12), (38, 30))},
    "wrench": {
        "pitch": ((1, 0), (3, 0), (8, 12), (14, 9), (24, 2), (38, 0)),
        "lean": ((1, 0), (3, 4), (7, 32), (12, 35), (19, 20), (27, 2), (32, -3), (38, 0)),
        "turn": ((1, 0), (3, 5), (7, 34), (12, 36), (20, 18), (29, -2), (38, 0)),
        "right": ((1, 0), (3, 0.02), (8, 0.17), (13, 0.20), (20, 0.14), (30, 0.01), (38, 0)),
        "back": ((1, 0), (8, 0.04), (16, 0.04), (30, 0), (38, 0)),
        "down": ((1, 0), (4, 0.01), (10, 0.08), (17, 0.05), (28, 0), (38, 0)),
        "arm.l": (-0.2, 10, 0), "arm.r": (-0.2, 34, 12),
        "steps": ((".r", 4, 9, 0.24, 0.02, 0.10), (".r", 21, 28, 0, 0, 0.09)),
        "base": ((1, 1), (38, 38))},
}
# trunk control: (share of the pitch, lean and turn it takes, frames it lags the pelvis)
TRUNK = (("c_spine_01.x", 0.45, 0.5), ("c_spine_02.x", 0.45, 1.0), ("c_neck.x", 0.12, 2.2), ("c_head.x", 0.12, 3.0))
PELVIS = 0.10


def ease(keys, f):
    """A monotone cubic (no overshoot) through `keys`, flat at both ends."""
    if f <= keys[0][0]:
        return keys[0][1]
    if f >= keys[-1][0]:
        return keys[-1][1]
    sl = [(b[1] - a[1]) / (b[0] - a[0]) for a, b in zip(keys, keys[1:])]
    m = [0.0] + [0.0 if a * b <= 0 else 2 * a * b / (a + b) for a, b in zip(sl, sl[1:])] + [0.0]
    i = next(i for i in range(len(sl)) if f <= keys[i + 1][0])
    h = keys[i + 1][0] - keys[i][0]
    u = (f - keys[i][0]) / h
    return ((1 + 2 * u) * (1 - u) ** 2 * keys[i][1] + u * (1 - u) ** 2 * h * m[i]
            + u * u * (3 - 2 * u) * keys[i + 1][1] + u * u * (u - 1) * h * m[i + 1])


def curves(act):
    return [fc for l in act.layers for s in l.strips for cb in s.channelbags for fc in cb.fcurves]


def show(rig, act):
    rig.animation_data.action = act
    rig.animation_data.action_slot = act.slots[0]


def knee(H, K0, H0, A0, A):
    """The knee for hip H and ankle A, bent in the plane the pose H0, K0, A0 bends in."""
    l1, l2 = (K0 - H0).length, (A0 - K0).length
    ax = (A - H).normalized()
    d = min((A - H).length, l1 + l2 - 1e-4)
    n = ((K0 - H0) - ax * (K0 - H0).dot(ax)).normalized()
    x = (l1 * l1 - l2 * l2 + d * d) / (2 * d)
    return H + ax * x + n * math.sqrt(max(l1 * l1 - x * x, 0.0))


def sole(rig, ankle):
    """How high the lowest skin round `ankle` stands over the ground in the pose shown."""
    body = next(o for o in bpy.data.objects if o.type == "MESH" and o.name.endswith("_body"))
    ev = body.evaluated_get(bpy.context.evaluated_depsgraph_get())
    pts = [body.matrix_world @ v.co for v in ev.to_mesh().vertices]
    ev.to_mesh_clear()
    return min(p.z for p in pts if p.z < ankle.z and (p - ankle).xy.length < 0.2)


def foot_at(steps, side, f):
    """Where `side`'s foot is at frame f, from its guard footprint: (right, back, how
    far it is set down off a guard that holds it above the ground, 0..1), its lift and its step's share 0..1."""
    at, lift, part = (0.0, 0.0, 0.0), 0.0, 0.0
    for s, f0, f1, right, back, high in steps:
        if s != side or f <= f0:
            continue
        u = min((f - f0) / (f1 - f0), 1.0)
        e = u * u * (3 - 2 * u)
        to = (right, back, 1.0 if right or back else 0.0)
        at = tuple(a + (b - a) * e for a, b in zip(at, to))
        if u < 1.0:
            lift, part = high * math.sin(math.pi * u), u
    return at, lift, part


def author(shape, clip, base, guard="IDLE", stand=None, times=None):
    """`guard`: the action whose first pose the clip leaves and comes back to; `stand`: the one whose footprints it stands
    on, when not the guard's; `times`: which frames of the base are played ((frame, base frame) keys)."""
    S = SHAPES[shape]
    times = times or S["base"]
    rig, sc, vl = bpy.data.objects["rig"], bpy.context.scene, bpy.context.view_layer
    W = rig.matrix_world.copy()
    Wi = W.inverted()
    pb = rig.pose.bones
    if clip + "_mocap" not in bpy.data.actions:
        bpy.data.actions[clip].name = clip + "_mocap"
        bpy.data.actions[clip + "_mocap"].use_fake_user = True
    elif clip in bpy.data.actions:
        bpy.data.actions.remove(bpy.data.actions[clip])
    src = bpy.data.actions[base + "_mocap" if base == clip else base]
    guard = bpy.data.actions[guard]
    act = src.copy()
    act.name, act.use_fake_user = clip, True
    held = {(fc.data_path, fc.array_index): fc.evaluate(1) for fc in curves(guard)}
    for old, fc in zip(curves(src), curves(act)):
        vals = []
        for f in range(1, LAST + 1):
            v = old.evaluate(ease(times, f) if len(times) > 2 else times[0][1] + (f - 1) * (times[1][1] - times[0][1]) / (LAST - 1))
            g = held.get((fc.data_path, fc.array_index), v)
            w = max(1.0 - (f - 1) / 4.0, 0.0) + max((f - (LAST - 8)) / 8.0, 0.0)      # out of and back into the guard
            if '"c_toes_fk' in fc.data_path:
                w = 1.0                                                                # flat feet: the soles are stood below
            vals.append(v + (g - v) * min(w, 1.0))
        fc.keyframe_points.clear()
        fc.keyframe_points.add(LAST)
        fc.keyframe_points.foreach_set("co", [c for f, v in enumerate(vals, 1) for c in (f, v)])
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.update()
    show(rig, act)

    def legs():
        return {s: (W @ pb["c_thigh_fk" + s].head, W @ pb["c_leg_fk" + s].head, W @ pb["c_foot_fk" + s].head,
                    (W @ pb["c_foot_fk" + s].matrix).to_3x3()) for s in SIDES}

    pose = []
    for f in range(1, LAST + 1):
        sc.frame_set(f)
        pose.append(legs())
    home = pose[0]
    sc.frame_set(1)
    if stand:
        show(rig, bpy.data.actions[stand])
        sc.frame_set(1)
        home = legs()
    gap = {s: sole(rig, home[s][2]) for s in SIDES}
    k = home[".l"][0].z / 0.83                                   # the infantry's hip height is 1

    show(rig, act)

    def turn(name, R, f):
        """Turn control `name` by the world rotation R about its own head, keyed."""
        p = pb[name]
        M = W @ p.matrix
        N = (R.to_matrix() @ M.to_3x3()).to_4x4()
        N.translation = M.translation
        was = p.rotation_euler.copy() if p.rotation_mode != "QUATERNION" else None
        p.matrix = Wi @ N
        vl.update()
        if was is None:
            p.keyframe_insert("rotation_quaternion", frame=f, group=name)
        else:
            p.rotation_euler = p.matrix_basis.to_euler(p.rotation_mode, was)
            p.keyframe_insert("rotation_euler", frame=f, group=name)
        vl.update()

    def body(share, f):
        return (Quaternion((0, 0, 1), -math.radians(ease(S["turn"], f)) * share)
                @ Quaternion((0, 1, 0), -math.radians(ease(S["lean"], f)) * share)
                @ Quaternion((1, 0, 0), math.radians(ease(S["pitch"], f)) * share))

    root = pb["c_root_master.x"]
    worst = 0.0
    for f in range(1, LAST + 1):
        sc.frame_set(f)
        feet = {}
        for s in SIDES:
            (right, back, down), lift, part = foot_at(S["steps"], s, f)
            feet[s] = (home[s][2] + Vector((-right * k, back * k, lift * k - gap[s] * down)), part)
        M = W @ root.matrix
        M.translation += Vector((-ease(S["right"], f), ease(S["back"], f), -ease(S["down"], f))) * k
        root.matrix = Wi @ M
        vl.update()
        turn("c_root_master.x", body(PELVIS, f), f)
        for _ in range(8):                                     # lower the pelvis until both legs reach
            short = 0.0
            for s in SIDES:
                H0, K0, A0, _r = pose[f - 1][s]
                H = W @ pb["c_thigh_fk" + s].head
                most = (K0 - H0).length + (A0 - K0).length - SLACK
                flat = (feet[s][0] - H).xy.length
                short = max(short, H.z - feet[s][0].z - math.sqrt(max(most * most - flat * flat, 0.0)))
            if short < 1e-4:
                break
            M = W @ root.matrix
            M.translation.z -= short
            root.matrix = Wi @ M
            vl.update()
        root.keyframe_insert("location", frame=f, group=root.name)
        for name, share, lag in TRUNK:
            turn(name, body(share, max(f - lag, 1)), f)
        pitch = math.radians(ease(S["pitch"], max(f - 1.5, 1)))
        blow = min(abs(ease(S["turn" if shape == "wrench" else "pitch"], max(f - 2, 1))) / 35.0, 1.0)
        for s, sign in ((".l", 1), (".r", -1)):
            share, out, behind = S["arm" + s]
            turn("c_arm_fk" + s, Quaternion((1, 0, 0), pitch * share + math.radians(behind) * blow)
                 @ Quaternion((0, 1, 0), -sign * math.radians(out) * blow), f)
        for s in SIDES:
            H0, K0, A0, _r = pose[f - 1][s]
            A, part = feet[s]
            H = W @ pb["c_thigh_fk" + s].head
            K = knee(H, K0, H0, A0, A)
            turn("c_thigh_fk" + s, ((W @ pb["c_leg_fk" + s].head) - H).rotation_difference(K - H), f)
            kn = W @ pb["c_leg_fk" + s].head
            turn("c_leg_fk" + s, ((W @ pb["c_foot_fk" + s].head) - kn).rotation_difference(A - kn), f)
            tip = Quaternion((1, 0, 0), math.radians(16) * math.sin(math.pi * part))      # a stepping foot hangs its toe
            now = (W @ pb["c_foot_fk" + s].matrix).to_3x3()
            turn("c_foot_fk" + s, (tip.to_matrix() @ home[s][3] @ now.inverted()).to_quaternion(), f)
            worst = max(worst, ((W @ pb["c_foot_fk" + s].head) - A).length)
    return {"clip": clip, "base": src.name, "scale": round(k, 3), "ankle_err_mm": round(worst * 1000, 2)}
