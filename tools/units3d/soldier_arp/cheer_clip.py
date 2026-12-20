"""A foot soldier's CHEER for his side's champion (BATTLE_PARLEY.md 6: at the duel's fate the winner's line raises its
weapons), authored on the arm's Auto-Rig Pro source over its guard, beside hit_clips.py whose helpers it uses.

exec() this in Blender with a foot source open and `__file__` set to this file's path (README beside this file), then:
    cheer("infantry")          # writes action CHEER; returns its numbers
CHEER leaves the first pose of the arm's `guard` and comes back to it (the shield arms' IDLE, their GARRISON; the
archers' IDLE, the bow down with no arrow, their STANDBY), played once, LAST frames at 30 a second: a dip, the weapon
thrust up over the head as the trunk squares up and the head goes back to shout, pumped down and thrust up again,
shaken aloft, then lowered to the guard. The feet stand on the guard's footprints throughout
(two-bone IK on the FK legs); the trunk, neck and head lag one another; the off arm follows its own path two frames
behind the weapon arm, so the two never move as one.

Directions are in the figure's frame (x to his right, y forward, z up; the figure faces -Y, his right is -X). An arm's
path is keys of (frame, upper arm's direction, elbow flexion in degrees); its upper arm is carried along the path by the
rotation that takes each frame's direction to the next (no twist of its own), the forearm bent about the guard's elbow
hinge, and the hand rides the forearm with an extra turn toward `aim`, the weapon's direction, by its `aim` share."""
import math
from pathlib import Path

import bpy
from mathutils import Quaternion, Vector

exec(open(Path(__file__).resolve().parent / "hit_clips.py").read())   # its helpers: ease, turn, shift, reach, legs, set_leg

LAST = 60
RETURN = 18   # the last frames, over which an arm's carried twist is taken out
# The body, as hit_clips' SHAPES: degrees about the figure's axes (pitch + forward, turn + to his right), metres down.
BODY = {
    "pitch": ((1, 0), (5, 6), (12, -9), (16, -7), (21, 2), (27, -10), (31, -8), (44, -6), (54, 0), (60, 0)),
    "lean": ((1, 0), (12, -3), (21, -1), (27, -4), (44, -3), (56, 0), (60, 0)),
    "turn": ((1, 0), (6, 2), (13, -14), (22, -10), (28, -15), (44, -12), (56, 0), (60, 0)),
    "down": ((1, 0), (5, 0.035), (11, 0.0), (20, 0.025), (26, 0.0), (44, 0.008), (55, 0.0), (60, 0)),
}
HEAD = ((1, 0), (6, 4), (13, -20), (18, -14), (23, -6), (29, -22), (34, -16), (40, -20), (46, -12), (56, 0), (60, 0))   # the head's own pitch: back to shout
TRUNK_SHARE = (("c_spine_01.x", 0.35, 0.5), ("c_spine_02.x", 0.40, 1.2), ("c_neck.x", 0.15, 2.0))
SHAKE = (31, 42, 7.0, 2.0)     # the weapon held aloft is shaken: first and last frame, degrees about the elbow's hinge, waves
# Per arm: its guard, the side whose weapon is shaken aloft, and per side the arm's path keys (frame, (x, y, z) upper
# arm, elbow flexion deg; None is the guard's own), its lag in frames and the hand's aim (frame, (x, y, z) weapon
# direction, share).
ARMS = {
    "infantry": {
        "guard": "IDLE", "shake": ".r",
        ".r": {"path": ((1, None, None), (6, (0.30, 0.45, -0.84), 40), (11, (0.45, 0.78, 0.43), 30), (15, (0.28, 0.20, 0.94), 14),
                        (17, (0.26, 0.15, 0.95), 12), (21, (0.48, 0.36, 0.80), 62), (27, (0.28, 0.20, 0.94), 14),
                        (30, (0.26, 0.15, 0.95), 12), (42, (0.30, 0.22, 0.93), 16), (48, (0.45, 0.75, 0.45), 32),
                        (55, (0.30, 0.42, -0.85), 42), (60, None, None)),
               "lag": 0, "aim": ((1, None, 0.0), (11, (0.10, 0.75, 0.66), 0.4), (15, (0.10, -0.05, 1.0), 0.45),
                                 (21, (0.12, 0.22, 0.97), 0.4), (27, (0.10, -0.05, 1.0), 0.45), (42, (0.10, 0.00, 1.0), 0.45),
                                 (48, (0.10, 0.70, 0.71), 0.4), (56, None, 0.0), (60, None, 0.0))},
        ".l": {"path": ((1, None, None), (8, None, None), (14, (-0.66, 0.58, 0.10), 85), (21, (-0.64, 0.58, 0.0), 92),
                        (27, (-0.70, 0.58, 0.16), 80), (42, (-0.66, 0.60, 0.10), 85), (55, None, None), (60, None, None)),
               "lag": 2, "aim": ()},
    },
    "archers": {   # the bow raised across over the head in the bow hand, the draw hand's fist pumped after it
        "guard": "IDLE", "shake": ".l",
        ".l": {"path": ((1, None, None), (6, (-0.45, 0.30, -0.84), 30), (12, (-0.40, 0.62, 0.68), 25), (16, (-0.22, 0.18, 0.96), 10),
                        (18, (-0.20, 0.14, 0.97), 8), (21, (-0.36, 0.30, 0.88), 45), (27, (-0.22, 0.18, 0.96), 10),
                        (30, (-0.20, 0.14, 0.97), 8), (42, (-0.24, 0.20, 0.95), 12), (48, (-0.42, 0.70, 0.56), 30),
                        (55, (-0.50, 0.20, -0.84), 35), (60, None, None)),
               "lag": 0, "aim": ((1, None, 0.0), (11, (0.90, 0.20, 0.38), 0.5), (15, (0.95, 0.10, 0.30), 0.8),
                                 (21, (0.92, 0.15, 0.36), 0.8), (27, (0.95, 0.10, 0.30), 0.8), (42, (0.95, 0.10, 0.30), 0.8),
                                 (48, (0.90, 0.25, 0.36), 0.5), (56, None, 0.0), (60, None, 0.0))},
        ".r": {"path": ((1, None, None), (6, (0.20, -0.30, -0.92), 60), (13, (0.45, 0.45, 0.10), 85), (18, (0.35, 0.55, 0.75), 75),
                        (23, (0.40, 0.50, 0.70), 92), (28, (0.33, 0.52, 0.78), 70), (40, (0.35, 0.55, 0.74), 75),
                        (46, (0.45, 0.40, 0.0), 85), (52, (0.20, -0.30, -0.92), 60), (58, None, None), (60, None, None)),
               "lag": 2, "aim": ()},   # by his side on its way: its guard (across his body) and the fist up are opposite
    },
}
# the infantry's clips on the other shield arms: the axe, the plate, the militiaman's own rig (his skirt is baked
# under the clip after it, militia_arp/README.md)
ARMS["axemen"] = ARMS["heavy_infantry"] = ARMS["militia"] = ARMS["infantry"]


def _fig(v):
    """A figure-frame direction (x his right, y forward, z up) in world axes."""
    return Vector((-v[0], -v[1], v[2])).normalized()


def _track(keys, f, guard):
    """A direction track's value at frame f: `guard` where a key holds None, eased component-wise key to key."""
    pts = [(k[0], guard if k[1] is None else _fig(k[1])) for k in keys]
    i = max(j for j in range(len(pts)) if pts[j][0] <= f) if f >= pts[0][0] else 0
    if i == len(pts) - 1:
        return pts[i][1]
    (fa, a), (fb, b) = pts[i], pts[i + 1]
    u = (f - fa) / (fb - fa)
    e = u * u * (3 - 2 * u)
    return a.lerp(b, e).normalized()


def _scalar(keys, f, guard):
    vals = [(k[0], guard if k[2] is None else k[2]) for k in keys]
    return ease(vals, f)


def _carried(spec, G, shaken):
    """Per frame 1..LAST, the rotation that carries the upper arm from the guard along its path (each frame's step the
    shortest turn, so no twist of its own), and its direction. A closed path still comes back twisted about the guard's
    direction (the holonomy of the path): that twist is taken out over the RETURN last frames, about the arm's own
    direction, so the clip ends on the guard exactly."""
    carry, last, out = Quaternion(), G["U0"], []
    for f in range(1, LAST + 1):
        t = max(f - spec["lag"], 1)
        U = _track(spec["path"], t, G["U0"])
        if shaken and SHAKE[0] <= t <= SHAKE[1]:          # shaken aloft: a small wave on the held arm
            u = (t - SHAKE[0]) / (SHAKE[1] - SHAKE[0])
            wave = math.radians(SHAKE[2]) * math.sin(2 * math.pi * SHAKE[3] * u) * math.sin(math.pi * u)
            U = (Quaternion(carry @ G["axis"], wave) @ U).normalized()
        carry = last.rotation_difference(U) @ carry
        last = U
        out.append((carry.copy(), U))
    q = out[-1][0]
    twist = q.angle * (1.0 if Vector(q.axis).dot(G["U0"]) >= 0.0 else -1.0)
    for i, (c, U) in enumerate(out):
        w = min(max((i + 1 - (LAST - RETURN)) / RETURN, 0.0), 1.0)
        out[i] = (Quaternion(U, -twist * w * w * (3 - 2 * w)) @ c, U)
    return out


def _rot(p, W):
    return (W @ p.matrix).to_3x3().to_quaternion()


def _set_rot(rig, name, T, f):
    """Key control `name` with world rotation T (about its own head)."""
    p = rig.pose.bones[name]
    turn(rig, name, T @ _rot(p, rig.matrix_world).inverted(), f)


def cheer(arm, clip="CHEER"):
    A = ARMS[arm]
    guard = A["guard"]
    rig, sc = bpy.data.objects["rig"], bpy.context.scene
    W, pb = rig.matrix_world, rig.pose.bones
    if clip in bpy.data.actions:
        bpy.data.actions.remove(bpy.data.actions[clip])
    g = bpy.data.actions[guard]
    act = g.copy()
    act.name, act.use_fake_user = clip, True
    held = {(fc.data_path, fc.array_index): fc.evaluate(1) for fc in curves(g)}
    for old, fc in zip(curves(g), curves(act)):                      # the guard's own breathing under it, eased back to its
        vals = []                                                    # first pose at both ends (a moving hold, never frozen)
        for f in range(1, LAST + 1):
            v = old.evaluate(f)
            h = held[(fc.data_path, fc.array_index)]
            w = max(1.0 - (f - 1) / 4.0, 0.0) + max((f - (LAST - 8)) / 8.0, 0.0)
            if '"c_toes_fk' in fc.data_path:
                w = 1.0
            vals.append(v + (h - v) * min(w, 1.0))
        fc.keyframe_points.clear()
        fc.keyframe_points.add(LAST)
        fc.keyframe_points.foreach_set("co", [c for f, v in enumerate(vals, 1) for c in (f, v)])
        for kp in fc.keyframe_points:
            kp.interpolation = "LINEAR"
        fc.update()
    show(rig, g)
    sc.frame_set(1)
    home = legs(rig)
    k = home[".l"][0].z / 0.83                                       # the infantry's hip height is 1
    guard_arm = {}
    for s in A:
        if s.startswith("."):
            S, E, H = (W @ pb["c_arm_fk" + s].head, W @ pb["c_forearm_fk" + s].head, W @ pb["c_hand_fk" + s].head)
            U0, F0 = (E - S).normalized(), (H - E).normalized()
            axis = U0.cross(F0).normalized()
            guard_arm[s] = {"U0": U0, "e0": math.degrees(U0.angle(F0)), "axis": axis,
                            "arm": _rot(pb["c_arm_fk" + s], W), "fore": _rot(pb["c_forearm_fk" + s], W),
                            "hand": _rot(pb["c_hand_fk" + s], W),
                            "aim0": (W @ pb["cc_weapon" + s].matrix).to_3x3() @ Vector((0, 1, 0))}
    show(rig, act)
    pose = []
    for f in range(1, LAST + 1):
        sc.frame_set(f)
        pose.append(legs(rig))

    def body(share, f, head=0.0):
        return (Quaternion((0, 0, 1), -math.radians(ease(BODY["turn"], f)) * share)
                @ Quaternion((0, 1, 0), -math.radians(ease(BODY["lean"], f)) * share)
                @ Quaternion((1, 0, 0), math.radians(ease(BODY["pitch"], f) * share + head)))

    carried = {s: _carried(A[s], G, s == A["shake"]) for s, G in guard_arm.items()}
    root = pb["c_root_master.x"]
    worst = 0.0
    out = {"wrist_max_deg": 0.0}
    for f in range(1, LAST + 1):
        sc.frame_set(f)
        shift(rig, Vector((0, 0, -ease(BODY["down"], f))) * k)
        turn(rig, "c_root_master.x", body(PELVIS, f), f)
        reach(rig, pose[f - 1], {s: home[s][2] for s in SIDES})
        root.keyframe_insert("location", frame=f, group=root.name)
        for name, share, lag in TRUNK_SHARE:
            turn(rig, name, body(share, max(f - lag, 1)), f)
        turn(rig, "c_head.x", body(0.10, max(f - 3.0, 1), ease(HEAD, max(f - 1.0, 1))), f)
        for s, G in guard_arm.items():
            spec = A[s]
            t = max(f - spec["lag"], 1)
            carry = carried[s][f - 1][0]
            e = _scalar(spec["path"], t, G["e0"])
            bend = Quaternion(carry @ G["axis"], math.radians(e - G["e0"]))
            _set_rot(rig, "c_arm_fk" + s, carry @ G["arm"], f)
            _set_rot(rig, "c_forearm_fk" + s, bend @ carry @ G["fore"], f)
            hand = bend @ carry @ G["hand"]
            if spec["aim"]:
                now = bend @ carry @ G["aim0"]
                want = _track([(a[0], a[1]) for a in spec["aim"]], t, now)
                share = ease([(a[0], a[2]) for a in spec["aim"]], t)
                hand = Quaternion().slerp(now.rotation_difference(want), share) @ hand
            _set_rot(rig, "c_hand_fk" + s, hand, f)
            fore = (W @ pb["c_hand_fk" + s].head) - (W @ pb["c_forearm_fk" + s].head)
            hand_y = (W @ pb["c_hand_fk" + s].matrix).to_3x3() @ Vector((0, 1, 0))
            out["wrist_max_deg"] = max(out["wrist_max_deg"], round(math.degrees(fore.angle(hand_y)), 1))
        for s in SIDES:
            worst = max(worst, set_leg(rig, s, pose[f - 1], home[s][2], home[s][3], f))
    out.update(clip=clip, arm=arm, frames=LAST, ankle_err_mm=round(worst * 1000, 2))
    return out
