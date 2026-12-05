"""The gun crew's turn in place: PIVOT_RIGHT and PIVOT_LEFT, authored on the source file with its own clip engine.

  Blender -b SOURCE/gun_04_low.blend --python tools/units3d/artillery_arp/pivot_clips.py -- [RIGHT] [LEFT] [--preview DIR] [--no-save]

Owner 2026-12-05: 兵人的所有转向动作都表现的非常僵硬，直接模型旋转一个角度 - a standing battery span as a board because the gun
crew had no pivot clips.  The source folder's `scripts/crew.py` (the engine) and `scripts/clips.py` are used as a library.

The convention is every arm's: the clip is IN PLACE in the model's frame and turns nothing itself - the map turns the piece 90
degrees at an even rate while the clip plays, so what is planted on the ground turns the other way under the model.  Here:
- the gun stands still in the model; its four wheels roll, the left pair against the right pair (the piece turns about its origin,
  between the fore wheels: every wheel runs its own side's arc, `x * angle / radius`);
- the gunner never leaves the breech: from MARCH's first pose (the pose the arm holds) he turns half toward the way the breech
  has to go, lays his weight on it and walks it round, and comes back square behind it into MARCH's first pose;
- his planted feet ride the ground (`turntable`): a foot down at frame a stands at Rz(turn(f) - turn(a)) of where it landed, so
  it never slides on the map; each landing is laid upstream by half the stance's turn, so it passes under him at mid-stance."""
import bpy, sys, os, math
A = "/Users/samuelzhang/game_design/assets/3D/model_wip/blender_output/units/artillery/"
_ARGV = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
exec(open(A + "scripts/crew.py").read()); exec(open(A + "scripts/clips.py").read())
_build = build; build = lambda c, quiet=False: None; _MARCH = mk_march(); build = _build      # MARCH as authored, not built again
M0 = {k: _MARCH.val(k, 0) for k in CH_DEFAULT}; F0 = {s: _MARCH._foot(s, 0) for s in SIDES}
PIVOT_N = 120                                   # 4 s: the other arms' pivots are 4.0 - 4.6 s, and the map holds a stepped turn to 4 s
WHEEL_X = abs(GB["wheel_F.l"].head_local.x)

def mk_pivot(side, N=PIVOT_N, station=(0.20, 1.31, 0.745), yaw=58.0, swing=10, period=22, first_land=18):
    """side "RIGHT": the piece turns to its right, so the ground turns LEFT (+) under the model and the breech has to go to the unit's left."""
    g = 1.0 if side == "RIGHT" else -1.0
    c = Clip("PIVOT_" + side, N, loop=False); c.sway_gain = 0.0; c.breath = (0.0, N); c.hide = {"rammer"}
    turn = lambda f: g * 90.0 * f / N                                           # how far the ground has turned under the model, deg
    # ---- the trunk: MARCH's first pose, half turned at the station, MARCH's first pose again
    hx, hy, hz = -g * station[0], station[1], station[2]; a, b = 24, 88        # at the station from a to b
    c.key(0, hips=(M0["hips_x"], M0["hips_y"], M0["hips_z"]), **{k: M0[k] for k in M0 if not k.startswith(("hips_", "gun_"))})
    c.key(N, hips=(M0["hips_x"], M0["hips_y"], M0["hips_z"]), **{k: M0[k] for k in M0 if not k.startswith(("hips_", "gun_"))})
    c.key(N - 4, hips=(M0["hips_x"], M0["hips_y"], M0["hips_z"]), hip_yaw=M0["hip_yaw"])
    for f in (a, b):
        c.key(f, hips=(hx, hy, hz), hip_yaw=g * yaw, hip_pitch=42.0, hip_roll=-g * 3.0, sp_pitch=-10.0, sp_yaw=-g * 20.0, sp_roll=g * 2.0, hd_yaw=-g * 26.0, hd_pitch=-12.0)
    lands = {"r" if g > 0 else "l": [first_land + period * i for i in range(4)], "l" if g > 0 else "r": [first_land + period // 2 + period * i for i in range(4)]}
    for i, f in enumerate(sorted(lands["l"] + lands["r"])[1:-1]):                 # he works: the hips drop onto each landing and the chest drives through it
        c.key(f + 2, hips=(None, None, hz - 0.018)); c.key(f + 8, hips=(None, None, hz + 0.004))
        c.key(f + 3, sp_pitch=-10.0 + 3.0, hip_roll=-g * 3.0 + (2.0 if i % 2 else -2.0))
    c.key((a + b) // 2, hd_yaw=-g * 38.0)                                       # a look along the piece to where the muzzle is going
    # ---- the feet on the turntable
    fwd = Rz(g * yaw) @ V((0, -1, 0)); lat = Rz(g * yaw) @ V((1, 0, 0)); H = V((hx, hy, 0))
    home = {s: H - fwd * 0.18 + lat * 0.13 * sg for s, sg in SIDES.items()}       # under him as he leans: behind the hips along his facing
    stance = period - swing; half = g * 90.0 * stance / N / 2.0
    con = {}
    for s in SIDES:
        last = lands[s][-1] + period                                              # the last step is home to MARCH's first stance
        con[s] = [(None, 0, V((*F0[s][0], 0)), F0[s][1])]
        for i, f in enumerate(lands[s]):      # (lift, land, where, heading): toes a little toward the way he goes; the last one half way back to square
            con[s].append((f - swing, f, Rz(-half) @ home[s], g * (yaw + 16.0) * (0.55 if i == len(lands[s]) - 1 else 1.0)))
        con[s].append((last - swing - 4, last, Rz(-(turn(N) - turn(last))) @ V((*F0[s][0], 0)), F0[s][1] - (turn(N) - turn(last))))      # (a longer step home)
        assert last <= N - 2, (s, last)
    def planted(k, f):                                                            # contact k as it stands at frame f
        lift, land, p, y = k; d = turn(f) - turn(land); q = Rz(d) @ p; return V((q.x, q.y)), y + d
    def feet(s, f):
        ks = con[s]; i = max(j for j, k in enumerate(ks) if k[0] is None or f >= k[0])
        if ks[i][0] is None or f >= ks[i][1]: xy, y = planted(ks[i], f); return xy, y, 0.0, None
        u = (f - ks[i][0]) / (ks[i][1] - ks[i][0]); e = u * u * u * (u * (6 * u - 15) + 10)
        (xa, ya), (xb, yb) = planted(ks[i - 1], f), planted(ks[i], f)             # both ends ride the ground: it leaves and meets it with no slip
        return xa.lerp(xb, e), ya + (yb - ya) * e, 0.075 * math.sin(math.pi * u) ** 2, u
    c.feet_fn = feet
    # ---- the hands: MARCH's shove on the breech ring, then turned with him, the nearer palm down on the breech's shoulder
    # (a flat palm on the gun with him turned folds the wrist 85 deg: the hand lies along its forearm instead - `via` places the WRIST, so
    #  each stands a hand's length off the metal and the fingers reach it)
    def turned(sg):
        if sg == g: return ("via", dict(frame="barrel", pos=(g * 0.02, 0.985, 0.985), pole=(sg * 0.8, 0.35, -0.5), grasp=0.25))      # the rear hand: on the round of the breech's end
        return ("via", dict(frame="barrel", pos=(-g * 0.05, 0.66, 1.06), pole=(sg * 0.8, 0.35, -0.5), grasp=0.25))                      # the fore hand: laid along the top of the breech (his fore shoulder stands over its end)
    for s, sg in SIDES.items():
        c.hand(s, 0, PUSH_L(sg)); c.hand(s, 6, turned(sg), blend=12); c.hand(s, b + 2, PUSH_L(sg), blend=14)
    c.prop("linstock", 0, LS_STOW); c.prop("rammer", 0, RAM_STOW)
    c.wheel_extra = lambda n, f: g * WHEEL_X * math.radians(90.0 * f / N) / WHEEL_R      # (build() signs it by the wheel's side)
    gates = _build(c); c.turn = turn
    print("PIVOT", side, gates, check(c), "gaps", {sd: (min(f for f, x, _ in c.gaplog if x == sd), max(f for f, x, _ in c.gaplog if x == sd), max(v for _, x, v in c.gaplog if x == sd)) for sd in {x for _, x, _ in c.gaplog}}, "hips z", [round(float(c.zs[f]), 2) for f in range(0, N + 1, 10)], "heel r", [round(c.pitch["r"][f]) for f in range(0, N + 1, 10)], "heel l", [round(c.pitch["l"][f]) for f in range(0, N + 1, 10)], "feet end", {s: (tuple(round(x, 3) for x in feet(s, N)[0]), round(feet(s, N)[1], 1)) for s in SIDES}, "march", {s: (tuple(round(x, 3) for x in F0[s][0]), F0[s][1]) for s in SIDES})
    return c

def preview(c, out, step=4):
    """tiles of the clip every `step` frames, the striped ground turned as the map turns under the piece: a 3/4 view and one from above"""
    exec(open(A + "scripts/view.py").read(), globals()); os.makedirs(out, exist_ok=True); use(c.name); gr = ground(True)
    for f in range(0, c.N + 1, step):
        gr.rotation_euler = (0, 0, math.radians(c.turn(f)))
        for tag, view, scale in (("q", (0.75, 0.65, 0.42), 4.4), ("top", (0.02, 0.05, 1.0), 4.6)):
            p = shots(out + "/x", views=(("v", view),), center=(0.0, 0.75, 0.75), scale=scale, res=480, frame=f, engine='BLENDER_EEVEE')[0]
            os.replace(p, "%s/%s_%s_%04d.png" % (out, c.name, tag, f))
    gr.rotation_euler = (0, 0, 0); ground(False)

if __name__ == "__main__":
    made = [mk_pivot(s) for s in ("RIGHT", "LEFT") if s in _ARGV or not [a for a in _ARGV if a in ("RIGHT", "LEFT")]]
    if "--preview" in _ARGV:
        for c in made: preview(c, _ARGV[_ARGV.index("--preview") + 1])
    if "--no-save" not in _ARGV: bpy.ops.wm.save_as_mainfile(filepath=A + "gun_04_low.blend")
