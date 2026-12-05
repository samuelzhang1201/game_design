"""The cavalry's melee clips, authored on the source file (owner 2026-12-05: the mounted melee is one motion over and
over, and a struck rider only slides - new motions wanted): three HITs, two BLOCKs and two more strikes (a thrust, a chop).

  Blender -b SOURCE/rider_clips.blend --enable-autoexec --python tools/units3d/cavalry_arp/melee_clips.py -- HIT [HIT_2 ...]
      (C11_OUT=<file>: saved there instead of rider_clips.blend, so several clips can be built side by side)
  ... -- HORSE          only the horse actions, their numbers printed; nothing saved
  ... -- MERGE a.blend b.blend ...   the rider and horse actions of those files brought into rider_clips.blend

The source's own `scripts/c10_clips.py` is used as a library (its `make()`: each clip is a pose track on its own horse
action; nothing of it is made or saved here).  New here: the HORSE reacts too - its action is the Idle (or the Head_But)
with offsets laid over its controls (`hover`: the body checked or shied, the head thrown up, a hoof stepped) - and the
rider's keys take a sideways lean (`lean_hook`: c10's keys have pitch and yaw only).  Every clip starts and ends in
GARRISON's guard (READY) and plays once, 30 frames a second; a clip's `contact` share in `army_art.csv` is its CONTACT
frame over its last frame."""
import bpy, sys, os, math
D = "/Users/samuelzhang/game_design/assets/3D/model_wip/blender_output/"
_ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
NAMES = ("HIT", "HIT_2", "HIT_3", "BLOCK", "BLOCK_2", "ATTACK_THRUST", "ATTACK_CHOP")
S6 = open(D + "heavy_cavalry/scripts/c6_seat.py").read(); S10 = open(D + "heavy_cavalry/scripts/c10_clips.py").read()
for _name, _old, _new in (("S6", 'bpy.ops.wm.save_as_mainfile(filepath=D + "heavy_cavalry/rider_00_seat.blend")', "pass"),      # c10 as a library: nothing made, nothing saved
                          ("S10", 'exec(open(D + "heavy_cavalry/scripts/c6_seat.py").read())', "exec(S6)"),
                          ("S10", 'if "--" in sys.argv: ONLY = tuple(sys.argv[sys.argv.index("--") + 1:])', "ONLY = ()"),
                          ("S10", 'bpy.ops.wm.save_as_mainfile(filepath=D + "heavy_cavalry/rider_clips.blend")', "pass")):
    assert _old in globals()[_name], _old; globals()[_name] = globals()[_name].replace(_old, _new)
if _ARGV[:1] != ["MERGE"]: exec(S10)
def _b(k, a, p, b): return _ss(k, a, p) * (1 - _ss(k, p, b))            # a pulse: up from frame a to its top at p, down to b

# ---- horse actions
def hmix(name, n, A, fa, B=None, fb=None, w=None, wt=None):
    """horse action `name`, n frames keyed from 1: action A read at its frame fa(k) (k = 0..n-1), blended toward action B at fb(k) by w(k);
    wt: {part of a control's name: factor on w} (a tail taken only part of the way)"""
    old = bpy.data.actions.get(name)
    if old: bpy.data.actions.remove(old)
    a = bpy.data.actions[A].copy(); a.name = name; a.use_fake_user = True
    SA = {(fc.data_path, fc.array_index): fc for fc in fcurves(bpy.data.actions[A])}
    SB = {(fc.data_path, fc.array_index): fc for fc in fcurves(bpy.data.actions[B])} if B else {}; sign = {}
    for key, fc in SA.items():                                        # one hemisphere per bone for the two clips' quaternions
        if key[0].endswith("rotation_quaternion") and key in SB: sign[key[0]] = sign.get(key[0], 0.0) + fc.evaluate(fa(0)) * SB[key].evaluate(fb(0))
    for fc in fcurves(a):
        key = (fc.data_path, fc.array_index); src = SA[key]; o = SB.get(key); sg = -1.0 if sign.get(key[0], 1.0) < 0 else 1.0
        g = next((f for sub, f in (wt or {}).items() if sub in fc.data_path), 1.0)
        v = [src.evaluate(fa(k)) if o is None else (1 - g * w(k)) * src.evaluate(fa(k)) + g * w(k) * sg * o.evaluate(fb(k)) for k in range(n)]
        fc.keyframe_points.clear()
        for t, y in enumerate(v): fc.keyframe_points.insert(t + 1, y, options={'FAST'})
        fc.update()
    return a
LEGS = {"fl": "_dupli_001.l", "fr": "_dupli_001.r", "hl": ".l", "hr": ".r"}
def plant(sfx, f, want, Rw, toe_down=0.0):
    """The horse's legs are FK (the body carries them): after the body is moved, this leg's thigh (pitch, abduction) and its hinge are
    turned until the fetlock (the hoof bone's head) is at `want`, and the hoof is given its world orientation `Rw` again (tipped `toe_down`
    deg when lifted).  Returns what is left of the distance, m."""
    HP = hr.pose.bones; th, lg, tf, toe = HP["c_thigh_fk" + sfx], HP["c_leg_fk" + sfx], HP["c_toes_fk" + sfx], HP["toes_01" + sfx]
    M0 = th.matrix.copy(); q0 = lg.rotation_quaternion.copy(); piv = M0.translation.copy(); w = np.array(want)
    def put(x):
        th.matrix = Matrix.Translation(piv) @ Matrix.Rotation(x[0], 4, 'X') @ Matrix.Rotation(x[1], 4, 'Y') @ Matrix.Translation(-piv) @ M0
        lg.rotation_quaternion = q0 @ Quaternion((0, 0, 1), x[2]); bpy.context.view_layer.update(); return np.array(toe.matrix.translation)
    x = np.zeros(3)
    for _ in range(5):
        p0 = put(x); e = w - p0
        if np.linalg.norm(e) < 2e-4: break
        J = np.column_stack([(put(x + d) - p0) / 0.01 for d in np.eye(3) * 0.01]); dx = np.linalg.lstsq(J, e, rcond=None)[0]; n = np.linalg.norm(dx)
        x = x + dx * min(1.0, 0.3 / n if n > 0 else 1.0)
    res = float(np.linalg.norm(w - put(x)))
    for _ in range(2):                                                # the hoof as it stood (it rides the cannon)
        dR = (Matrix.Rotation(math.radians(toe_down), 3, 'X') @ Rw @ toe.matrix.to_3x3().inverted()).to_4x4(); h = Matrix.Translation(tf.matrix.translation)
        tf.matrix = h @ dR @ h.inverted() @ tf.matrix; bpy.context.view_layer.update()
    for pb in (th, lg, tf): pb.keyframe_insert("rotation_quaternion", frame=f, group=pb.name)
    sc.frame_set(f); return res
def hover(a, fn, hold=()):
    """Offsets laid over horse action `a`, frame by frame: fn(k) -> {"root": (dx, dy, dz m, pitch, roll, yaw deg), "neck" / "head": (pitch, yaw),
    "fl" / "fr" / "hl" / "hr": (dx, dy, dz[, toe down deg])}, world axes (+X = the rider's left, -Y = forward; pitch + = nose up, roll + = the
    top to the left, yaw + = the forehand to the left), each about the control's own place.  Every hoof stays where the action had it
    (`plant`), or goes where its own offset says: a step; a hoof in `hold` stays where the action's FIRST frame had it (an action mixed
    from two clips drifts its standing hooves)."""
    HP = hr.pose.bones; hr.animation_data.action = a; hr.animation_data.action_slot = a.slots[0]; f0, f1 = map(int, a.frame_range); R3 = lambda d, ax: Matrix.Rotation(math.radians(d), 3, ax); worst = 0.0
    def lay(bn, f, R, d=Vector()):
        pb = HP[bn]; piv = pb.matrix.translation.copy()
        pb.matrix = Matrix.Translation(piv + d) @ R.to_4x4() @ Matrix.Translation(-piv) @ pb.matrix
        pb.keyframe_insert("location", frame=f, group=bn); pb.keyframe_insert("rotation_quaternion" if pb.rotation_mode == 'QUATERNION' else "rotation_euler", frame=f, group=bn)
        sc.frame_set(f)                                               # (the keys are in: the frame is read again, so the next control starts from this one's result)
    sc.frame_set(f0); toe0 = {nm: HP["toes_01" + LEGS[nm]].matrix.copy() for nm in hold}
    for f in range(f0, f1 + 1):
        sc.frame_set(f); o = fn(f - f0); toe = {nm: HP["toes_01" + sfx].matrix.copy() for nm, sfx in LEGS.items()}; toe.update(toe0)
        if "root" in o: dx, dy, dz, pitch, roll, yaw = o["root"]; lay("c_root_master.x", f, R3(yaw, 'Z') @ R3(roll, 'Y') @ R3(-pitch, 'X'), Vector((dx, dy, dz)))
        for nm, bn in (("neck", "c_neck_master.x"), ("head", "c_head.x")):
            if nm in o: lay(bn, f, R3(o[nm][1], 'Z') @ R3(-o[nm][0], 'X'))
        for nm, sfx in LEGS.items():
            d = o.get(nm, (0, 0, 0)); worst = max(worst, plant(sfx, f, toe[nm].translation + Vector(d[:3]), toe[nm].to_3x3(), d[3] if len(d) > 3 else 0.0))
    print("   hover", a.name, "worst hoof residual mm", round(worst * 1000, 1)); return a
def hreport(name):
    """the action's numbers: how far the saddle, the head and each hoof go from its first frame, the lowest the horse's mesh comes"""
    HP = hr.pose.bones; a = bpy.data.actions[name]; hr.animation_data.action = a; hr.animation_data.action_slot = a.slots[0]; f0, f1 = map(int, a.frame_range); rows = {}; low = 9.0
    hoof = [n for n in ("toes_01.l", "toes_01.r", "toes_01_dupli_001.l", "toes_01_dupli_001.r") if n in HP]
    for f in range(f0, f1 + 1):
        sc.frame_set(f); s = Vector(pts(idx).mean(0)); h = HP["head.x"].matrix.translation.copy()
        rows[f] = (s, h, [HP[n].matrix.translation.copy() for n in hoof]); low = min(low, lowest(hm))
    s0, h0, t0 = rows[f0]; mm = lambda v: tuple(round(x * 1000) for x in v)
    print("HORSE", name, f0, f1, "| lowest mesh point mm", round(low * 1000), "| end - start mm: saddle", mm(rows[f1][0] - s0), "head", mm(rows[f1][1] - h0), "| hooves", hoof)
    for f in range(f0, f1 + 1, 2): print("   f", f, "saddle", mm(rows[f][0] - s0), "head", mm(rows[f][1] - h0), "hooves z", [round((p.z - q.z) * 1000) for p, q in zip(rows[f][2], t0)], "x", [round((p.x - q.x) * 1000) for p, q in zip(rows[f][2], t0)])
def _idle(k): return 1 + k
HORSE = {
    # the frontal blow: the horse checks - thrown up off its forehand (a third of the Rear's rise: the fore hooves leave the ground, the left
    # higher and down a little later), set back on its hocks, its head thrown up - comes down, and its forehand dips as it lands
    "Idle_hit": lambda: hover(hmix("Idle_hit", 30, "Idle", _idle, "Rear", lambda k: 16 + 10 * _ss(k, 3, 9), lambda k: 0.34 * _b(k, 3, 9, 23)), lambda k: {
        "root": (0, 0.03 * _b(k, 3, 8, 20) - 0.015 * _b(k, 18, 23, 29), -0.02 * _b(k, 20, 23, 28), -1.2 * _b(k, 20, 23, 28), 0, 0),
        "neck": (2.0 * _b(k, 3, 7, 18) - 1.5 * _b(k, 19, 23, 29), 0), "head": (9 * _b(k, 3, 6, 16) - 3 * _b(k, 20, 23, 28), 0),
        "fl": (0, -0.04 * _b(k, 4, 10, 20), 0.07 * _b(k, 4, 10, 19) + 0.035 * _b(k, 16, 20, 24), 12 * _b(k, 4, 10, 22))}, hold=("hl", "hr")),
    # struck from the LEFT: the horse is driven sideways - its body over to the right, the right fore and then the right hind stepped out
    # under it, its head down and toward the blow - and steps back
    "Idle_hit_l": lambda: hover(hmix("Idle_hit_l", 32, "Idle", _idle), lambda k: {
        "root": (-0.16 * _ss(k, 3, 11) * (1 - _ss(k, 18, 29)) + 0.02 * _b(k, 24, 28, 31), 0.015 * _b(k, 3, 9, 22), -0.03 * _b(k, 3, 8, 18), -1.5 * _b(k, 3, 8, 18), -5.5 * _b(k, 3, 8, 19) + 1.5 * _b(k, 18, 23, 31), -2.0 * _b(k, 3, 9, 22)),
        "neck": (-3.0 * _b(k, 3, 8, 20), 3.0 * _b(k, 4, 10, 24)), "head": (-6 * _b(k, 3, 7, 18), 8 * _b(k, 4, 10, 24)),
        "fr": (-0.18 * (_ss(k, 4, 9) - _ss(k, 22, 27)), 0, 0.09 * _b(k, 4, 6.5, 9) + 0.07 * _b(k, 22, 24.5, 27), 14 * _b(k, 4, 6.5, 9) + 12 * _b(k, 22, 24.5, 27)),
        "hr": (-0.14 * (_ss(k, 7, 12) - _ss(k, 18, 23)), 0, 0.07 * _b(k, 7, 9.5, 12) + 0.06 * _b(k, 18, 20.5, 23), 10 * _b(k, 7, 9.5, 12) + 9 * _b(k, 18, 20.5, 23))}),
    # struck from the RIGHT: the horse shies - its forehand a step to the left (left fore, then right), head up and away, and steps back
    "Idle_hit_r": lambda: hover(hmix("Idle_hit_r", 36, "Idle", _idle), lambda k: {
        "root": (0.02 * _b(k, 3, 10, 24), 0.015 * _b(k, 3, 9, 24), -0.02 * _b(k, 3, 8, 18), 2.0 * _b(k, 3, 8, 18), 3.5 * _b(k, 3, 8, 20), 10.0 * _ss(k, 4, 12) * (1 - _ss(k, 20, 31))),
        "neck": (3.5 * _b(k, 3, 7, 20), 3.0 * _b(k, 3, 9, 26)), "head": (10 * _b(k, 3, 6, 18), 7 * _b(k, 3, 9, 26)),
        "fl": (0.20 * (_ss(k, 4, 9) - _ss(k, 24, 29)), 0, 0.09 * _b(k, 4, 6.5, 9) + 0.08 * _b(k, 24, 26.5, 29), 16 * _b(k, 4, 6.5, 9) + 14 * _b(k, 24, 26.5, 29)),
        "fr": (0.20 * (_ss(k, 8, 13) - _ss(k, 20, 25)), 0, 0.09 * _b(k, 8, 10.5, 13) + 0.08 * _b(k, 20, 22.5, 25), 16 * _b(k, 8, 10.5, 13) + 14 * _b(k, 20, 22.5, 25))}),
    # the crossing guard: the horse braces under the blow - set back and down, its head ducked away to the left, clear of the shaft over its neck
    "Idle_block": lambda: hover(hmix("Idle_block", 24, "Idle", _idle), lambda k: {
        "root": (0.02 * _b(k, 10, 14, 22), 0.05 * _b(k, 10, 14, 22), -0.02 * _b(k, 10, 14, 21), 1.5 * _b(k, 10, 14, 21), 1.0 * _b(k, 10, 14, 21), 0),
        "neck": (-2.0 * _b(k, 5, 11, 21), 2.0 * _b(k, 5, 11, 21)), "head": (-4 * _b(k, 5, 11, 21), 6 * _b(k, 5, 11, 21))}),
    "Idle_block2": lambda: hover(hmix("Idle_block2", 22, "Idle", _idle), lambda k: {
        "root": (-0.02 * _b(k, 6, 11, 20), 0.01 * _b(k, 8, 12, 20), 0, 0, -1.2 * _b(k, 6, 11, 20), -1.5 * _b(k, 6, 11, 20)), "head": (3 * _b(k, 8, 11, 19), 4 * _b(k, 6, 11, 20))}),
    # the thrust: the Head_But (the horse gathers back and lunges, frames 15-21) taken from and back to the Idle; its tail a third of the
    # way only (the clip's own streams out behind as at a gallop)
    "But_thrust": lambda: hmix("But_thrust", 40, "Idle", _idle, "Head_But", lambda k: 1 + min(k, 29), lambda k: _ss(k, 0, 7) * (1 - _ss(k, 29, 39)), wt={"c_tail": 0.35}),
    # the chop: the horse comes up off its forehand as the lance is raised (three tenths of the Rear's rise, the knees folding, the left fore
    # the higher), comes down with the blow, and its forehand dips as it lands
    "Rear_chop": lambda: hover(hmix("Rear_chop", 52, "Idle", _idle, "Rear", lambda k: 16 + 10 * _ss(k, 6, 17), lambda k: 0.30 * _b(k, 6, 17, 27)), lambda k: {
        "root": (0, 0, -0.02 * _b(k, 25, 28, 34), -1.5 * _b(k, 25, 28, 34), 0, 0),
        "neck": (-2.0 * _b(k, 24, 28, 36), 0), "head": (-6 * _b(k, 24, 28, 36), 0),
        "fl": (0, -0.04 * _b(k, 7, 17, 26), 0.06 * _b(k, 7, 17, 25) + 0.03 * _b(k, 22, 25, 28), 12 * _b(k, 7, 17, 27))}, hold=("hl", "hr")),
}

# ---- the rider
def lean_hook(fn):
    """fn(k) -> deg the pelvis, the chest and the head lean to the rider's LEFT (a blow from the side); the lance's frame goes with the
    shoulders, out to the right most of the way, in to the left less (carried in, its butt goes into the thigh and the horse's flank)"""
    def hook(k, tp, p):
        a, b, c = fn(k); r0 = Vector(SEAT["root"]); RY = lambda d: Matrix.Rotation(math.radians(d), 4, 'Y')
        tp["pelvis"] = tp["pelvis"] @ Matrix.Translation(r0) @ RY(a) @ Matrix.Translation(-r0)
        tp["chest"] = tp["chest"] @ RY(b); tp["head"] = tp["head"] @ RY(c)
        tp["spear"] = Matrix.Translation(tp["chest"].to_3x3() @ Vector(((0.2 if b < 0 else 0.15) * math.radians(b), 0, 0))) @ tp["spear"]
    return hook
def _clips():
    HIT_OFFS = {"head": -1.5, "spear_y": -1.0, "spear_z": -1.0}             # the head a frame and a half behind the trunk, the lance dragging
    GUARD_OFFS = {"chest": 1.0, "head": 2.0, "spear_y": -1.0, "spear_z": -1.0}
    EL = (500.0, 0.14)                                                      # GARRISON's "elbow_low": the guard these clips start and end in is solved as GARRISON's
    # HIT (30 frames, CONTACT 3): braced, then rocked back in the saddle as the horse comes up under him - the trunk thrown back, the chin
    # dipping after it, the lance tip kicked up, both fists carried back with the shoulders - forward past the guard, and settled
    HFL = K(READY, chest=(2, 0), head=(-2, 0))
    HJ1 = K(READY, spear=(-0.38, -0.02, 1.78), spear_y=tip(40, 5), chest=(-17, 3), head=(13, 0), root_d=(0, 0.035, 0), rein=(0.19, -0.09, 1.81))
    HJ2 = K(READY, spear=(-0.38, 0.04, 1.80), spear_y=tip(50, 8), chest=(-24, 5), head=(8, 0), root_d=(0, 0.05, 0), rein=(0.18, -0.05, 1.83))
    HRB = K(READY, spear=(-0.37, -0.17, 1.69), spear_y=tip(13, 0), chest=(8, 0), head=(-4, 0), root_d=(0, -0.015, 0))
    # HIT_2 (32, CONTACT 3): struck from the left - a glance at it, the trunk knocked over to the right (lean) and turned, the lance knocked down
    # and out with it (the frontal blow throws the tip UP: the three hits part at a glance), back past upright
    H2F = K(READY, chest=(1, 5), head=(0, 8))
    H2A = K(READY, spear=(-0.43, -0.12, 1.71), spear_y=tip(14, 16), chest=(-3, -12), head=(4, 12), root_d=(-0.04, 0.01, 0))
    H2B = K(READY, spear=(-0.45, -0.11, 1.70), spear_y=tip(6, 24), chest=(-4, -18), head=(3, 12), root_d=(-0.055, 0.02, 0), rein=(0.16, -0.15, 1.80))
    H2R = K(READY, spear=(-0.37, -0.15, 1.70), spear_y=tip(22, -2), chest=(4, 7), head=(-2, -4), root_d=(0.012, 0, 0))
    # HIT_3 (36, CONTACT 3): struck from the right, on the lance side - the tip knocked up, the trunk over to the left while the horse shies under him
    H3F = K(READY, chest=(1, -5), head=(0, -8))
    H3A = K(READY, spear=(-0.36, -0.12, 1.76), spear_y=tip(32, -4), chest=(-6, 9), head=(6, -11), root_d=(0.03, 0.01, 0))
    H3B = K(READY, spear=(-0.36, -0.10, 1.78), spear_y=tip(40, -6), chest=(-9, 12), head=(5, -10), root_d=(0.045, 0.02, 0))
    H3R = K(READY, spear=(-0.39, -0.15, 1.70), spear_y=tip(16, 4), chest=(4, -5), head=(-2, 4), root_d=(-0.012, 0, 0))
    # BLOCK (24, CONTACT 11.5): the crossing guard - the fist brought in before the right breast and the shaft laid across the front, tip up
    # and over the horse's neck to the LEFT (the butt goes out to the right, clear of the thigh), the rider crouched in behind it, head
    # ducked; the blow drives it back onto him.  (the shaft raised steep on the right read as a salute, the arm reaching out straight)
    BRS = K(READY, spear=(-0.35, -0.17, 1.78), spear_y=tip(32, -12), chest=(2, 2), head=(0, -4))
    PAR = K(READY, spear=(-0.31, -0.18, 1.84), spear_y=tip(44, -34), chest=(7, 6), head=(6, -12), root_d=(0, -0.01, -0.01))
    PAR2 = K(PAR, spear=(-0.30, -0.14, 1.85), spear_y=tip(50, -40), chest=(-3, 9), head=(9, -10), root_d=(0, 0.02, 0))
    BRB = K(READY, spear=(-0.35, -0.17, 1.77), spear_y=tip(30, -10), chest=(1, 2), head=(0, -3))
    # BLOCK_2 (22, CONTACT 9.5): the beat - the shaft swept out low to the right, knocking the blow aside, the trunk turned after it
    # (no further than 38 deg: gripped 0.6 m above the butt, the butt end comes round into the rider - why there is no flat sweep to the right)
    B2G = K(READY, spear=(-0.36, -0.13, 1.72), spear_y=tip(25, -2), chest=(0, 4), head=(0, -6))
    BEAT = K(READY, spear=(-0.46, -0.10, 1.71), spear_y=tip(8, 32), chest=(5, -20), head=(2, -12), root_d=(-0.015, 0, 0))
    BEAT2 = K(BEAT, spear=(-0.47, -0.08, 1.71), spear_y=tip(5, 38), chest=(6, -24))
    B2R = K(READY, spear=(-0.40, -0.13, 1.70), spear_y=tip(20, 10), chest=(1, -6), head=(0, -3))
    # ATTACK_THRUST (40, on the horse's lunge): from the guard's low fist - drawn back beside the hip as the horse gathers, the shoulder raised,
    # then driven level and forward with its lunge, the trunk going in after it (the upper arm hangs through it all: a couched lance puts the elbow over the shoulder)
    TD1 = K(READY, spear=(-0.39, -0.06, 1.71), spear_y=tip(14, 5), chest=(-2, -8), head=(1, 4), clav=3)
    TD2 = K(READY, spear=(-0.40, 0.00, 1.70), spear_y=tip(10, 6), chest=(-5, -14), head=(3, 8), clav=5, root_d=(0, 0.02, 0))
    TDR = K(READY, spear=(-0.40, -0.32, 1.74), spear_y=tip(-2, 5), chest=(30, -4), head=(-14, -2), root_d=(0, -0.06, -0.015), pelvis_pitch=7.0)
    TDH = K(TDR, spear=(-0.40, -0.26, 1.75), spear_y=tip(0, 5), chest=(27, -4))
    TRC = K(READY, spear=(-0.39, -0.15, 1.71), spear_y=tip(14, 2), chest=(7, -2), head=(-3, 0))
    # ATTACK_CHOP (52, CONTACT 25): ATTACK_ARC's keys the other way - the fist lifted and the tip raised high by the forearm while the horse
    # comes up, the shoulder raised to wind up (the fist drawn back to the shoulder as the trunk goes back: left out in front, the arm
    # reaches for it straight), then struck down forward to the right as the horse comes down, the tip carried on low and rebounding,
    # and hauled back to the guard by the trunk and the shoulder
    CRS = K(READY, spear=(-0.41, -0.19, 1.82), spear_y=tip(40, 2), chest=(0, 2), head=(0, -2))
    CTP = K(TOP, spear=(-0.47, -0.22, 1.90), chest=(-3, 6), head=(-6, 2), clav=4)
    CTP2 = K(TOP2, spear=(-0.46, -0.17, 1.90), chest=(-6, 9), head=(-4, 0), clav=10, rein=(0.19, -0.14, 1.80))
    CMD = K(MIDA, chest=(8, -6), head=(0, -6))
    CLW = K(LOW, chest=(17, -14), head=(6, -10))
    CLW2 = K(LOW2, chest=(19, -16), head=(6, -10))
    CLW3 = K(LOW, spear_y=tip(-24, 13), chest=(12, -12), head=(5, -8))
    CRC = K(MIDA, spear_y=tip(6, 8), chest=(-1, -2), head=(1, -3), clav=6, root_d=(0, 0.015, 0))
    ONCE = {"once": True, "spline": True, "elbow_low": EL}
    return {
        "HIT": ("Idle_hit", [(0, READY), (3 / 30, HFL), (6 / 30, HJ1), (10 / 30, HJ2), (18 / 30, HRB), (24 / 30, CREB), (27 / 30, READY), (1, READY)], dict(ONCE, offs=HIT_OFFS)),
        "HIT_2": ("Idle_hit_l", [(0, READY), (3 / 32, H2F), (6 / 32, H2A), (10 / 32, H2B), (19 / 32, H2R), (26 / 32, CREB), (29 / 32, READY), (1, READY)],
                  dict(ONCE, offs=HIT_OFFS, parts=dict(PARTS, spear=(1.0, 0.8)),      # (as HIT_3: the horse steps out from under the lance)
                       hook=lean_hook(lambda k: (-7 * _b(k, 3, 9, 21), -22 * _b(k, 3, 9, 21) + 5 * _b(k, 17, 22, 30), 11 * _b(k, 3, 8, 20))))),
        "HIT_3": ("Idle_hit_r", [(0, READY), (3 / 36, H3F), (6 / 36, H3A), (11 / 36, H3B), (21 / 36, H3R), (29 / 36, CREB), (33 / 36, READY), (1, READY)],
                  dict(ONCE, offs=HIT_OFFS, parts=dict(PARTS, spear=(1.0, 0.8)),      # (the horse steps 0.2 m from under the lance: at its usual lag and share the fist is left 9 cm out of reach)
                       hook=lean_hook(lambda k: (5 * _b(k, 3, 9, 22), 15 * _b(k, 3, 9, 22) - 4 * _b(k, 19, 24, 33), -8 * _b(k, 3, 8, 21))))),
        "BLOCK": ("Idle_block", [(0, READY), (5 / 24, BRS), (11 / 24, PAR), (14 / 24, PAR2), (19 / 24, BRB), (23 / 24, READY), (1, READY)], dict(ONCE, offs=GUARD_OFFS, anat=2.0, palm=40.0)),
        "BLOCK_2": ("Idle_block2", [(0, READY), (4 / 22, B2G), (9 / 22, BEAT), (12 / 22, BEAT2), (17 / 22, B2R), (21 / 22, READY), (1, READY)], dict(ONCE, offs=GUARD_OFFS, anat=2.0, palm=40.0)),
        "ATTACK_THRUST": ("But_thrust", [(0, READY), (8 / 40, TD1), (14 / 40, TD2), (19 / 40, TDR), (22 / 40, TDH), (30 / 40, TRC), (36 / 40, CREB), (39 / 40, READY), (1, READY)],
                          dict(ONCE, offs=STRIKE_OFFS, anat=2.0, palm=40.0)),
        "ATTACK_CHOP": ("Rear_chop", [(0, READY), (6 / 52, CRS), (13 / 52, CTP), (18 / 52, CTP2), (23 / 52, CMD), (26 / 52, CLW), (29 / 52, CLW2), (33 / 52, CLW3), (40 / 52, CRC), (47 / 52, CREB), (50 / 52, READY), (1, READY)],
                        dict(ONCE, offs=STRIKE_OFFS, anat=2.0, palm=40.0)),
    }
if _ARGV[:1] == ["MERGE"]:
    for path in _ARGV[1:]:                                            # a build file is named after its clip: only that clip and its own horse action are taken
        clip = os.path.splitext(os.path.basename(path))[0]; assert clip in NAMES, clip
        for step in (0, 1):                                           # (the file holds this file's older copies of the other clips too)
            name = clip if step == 0 else bpy.data.actions[clip]["horse"]
            if name in bpy.data.actions: bpy.data.actions.remove(bpy.data.actions[name])
            with bpy.data.libraries.load(path, link=False) as (src, dst): dst.actions = [name]
            assert dst.actions[0].name == name, (name, dst.actions[0].name); dst.actions[0].use_fake_user = True
        print("MERGED", clip, "on", bpy.data.actions[clip]["horse"], tuple(bpy.data.actions[clip].frame_range))
    bpy.ops.wm.save_as_mainfile(filepath=D + "heavy_cavalry/rider_clips.blend")
elif "HORSE" in _ARGV:
    for _n, _f in HORSE.items(): _f(); hreport(_n)
else:
    MELEE = _clips(); CLIPS.update(MELEE)
    for _n in _ARGV:
        HORSE[MELEE[_n][0]](); hreport(MELEE[_n][0]); make(_n)
    SEAT.update(BASE)
    bpy.ops.wm.save_as_mainfile(filepath=os.environ.get("C11_OUT", D + "heavy_cavalry/rider_clips.blend"))
