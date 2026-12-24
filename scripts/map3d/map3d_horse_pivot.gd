class_name Map3DHorsePivot
extends RefCounted
## A mounted figure's pivot for ANY committed turn, leaving and rejoining MARCH (a Map3DPivotProvider
## `solve`; data/army/unit_locomotion.csv names it and each arm's plan). The body's yaw is the
## caller's (yaw0 - turn x phase) and the root is never moved. The installed PIVOT clips run
## STANDBY(0) -> STANDBY(0), far from any MARCH pose, so playing them cannot join MARCH; this solves
## the whole operation instead: every hoof steps once per PLAN.step_deg of turn (at least twice),
## hoof i in the i-th quarter of each step, through the stand turned by the step's share of the turn.
## Before its first step a hoof stands where MARCH left it; its last step lands it where MARCH, turned
## by the whole turn, takes it up. The hooves in the air at PLAN.march_phase step first in the first
## step and last in the last, so none hangs in the air; the body blends MARCH -> stand and back
## (`_blend`). The stand is PLAN.stand_clip's pose with each hoof seated by IK until its lowest patch
## vertex touches the seated plane. Legs are solved by Map3DCavalryPivot against hoof frames planted
## in the ground (its START frame, turning with the body), so phase 0 and 1 are
## MARCH(PLAN.march_phase) exactly. Reads no clock or state.
##
## A plan (JSON; its `note` says what each value is) also names where the bones' landmarks come from:
## `landmarks`, a Map3DRoyalLocomotionSource, or without it the skin's own bind pose (landmarks_of).

## What solving a model's turns starts from (bind), or why it cannot be turned.
class Bound:
	var ok := false
	var reason := ""
	var plan: Dictionary = {}  ## the arm's, as its file has it
	var rest: Dictionary = {}  ## the solver's (Map3DCavalryPivot)
	var patches: Dictionary = {}  ## hoof -> its patch (patches)
	var stand: Dictionary = {}  ## the seated stand: bone name -> its local
	var riders: Dictionary = {}  ## the bones of the rider and his gear
	var turns: Dictionary[int, Turn] = {}  ## by turn_udeg

	static func refused(p_reason: String) -> Bound:
		var out := Bound.new()
		out.reason = p_reason
		return out


## The phase-independent part of one turn of a model (prepared).
class Turn:
	var march: Dictionary = {}  ## MARCH's locals at the plan's phase, which the turn leaves and rejoins
	var horse_w := 0.0  ## the share of the turn the horse eases over
	var rider_w := 0.0  ## and the rider
	var op: Dictionary = {}  ## the solver's operation, at phase 0
	var kernel: Map3DCavalryPivot.Prepared


const _Pivot: GDScript = preload("res://scripts/map3d/map3d_cavalry_pivot.gd")
const _Math: GDScript = preload("res://scripts/map3d/map3d_cavalry_pivot_math.gd")
const Provider = preload("res://scripts/map3d/map3d_pivot_provider.gd")
# The installed pivots' hoof order (left fore, left hind, right fore, right hind): diagonal steps.
const HOOVES: Array[String] = ["FrontHoof.L", "HindHoof.L", "FrontHoof.R", "HindHoof.R"]
const _CHAINS: Dictionary = {
	"FrontHoof": ["FrontScapula", "FrontUpperArm", "FrontForearm", "FrontCannon", "FrontHoof"],
	"HindHoof": ["HindThigh", "HindShin", "HindCannon", "HindHoof"]}
# Skeleton-space axis whose positive turn is the kernel's positive (RIGHT, decreasing) yaw.
const TURN_AXIS: Vector3 = Vector3(0.0, -1.0, 0.0)
const _ZERO: Transform3D = Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)

static var _plans: Dictionary = {}  ## plan path -> the decoded plan
const BOUND: StringName = &"horse_pivot_bound"  # the mesh's and skeleton's meta that keeps the binding (bind)
const CONTACT_CACHE: int = 64  # turns whose contact plans a model keeps (cleared whole when full)


## One phase of a `turn_udeg` pivot on `clip` by the plan at `plan_path`.
static func solve(player: AnimationPlayer, skeleton: Skeleton3D, clip: String, turn_udeg: int,
		phase: float, plan_path: String) -> Map3DPivotPose:
	if clip != ("PIVOT_RIGHT" if turn_udeg > 0 else "PIVOT_LEFT"):
		return Map3DPivotPose.refused("clip %s does not turn %d" % [clip, turn_udeg])
	if turn_udeg == 0 or phase < 0.0 or phase > 1.0:
		return Map3DPivotPose.refused("request")
	var bound := bind(player, skeleton, plan_path)
	if not bound.ok:
		return Map3DPivotPose.refused(bound.reason)
	var turn := prepared(player, skeleton, bound, turn_udeg)
	if not turn.kernel.ok:
		return Map3DPivotPose.refused(turn.kernel.reason)
	var op: Dictionary = turn.op.duplicate()
	op.phase = phase
	return _Pivot.sample_prepared(turn.kernel, _blend(turn, bound, phase), op)


## The phase-independent part of a `turn_udeg` pivot for this model, built once and kept (at most
## CONTACT_CACHE turns a model).
## MARCH keys only some channels; the rest keep whatever the skeleton held. From the rest pose, seek
## the turn's pivot clip first, so the kept MARCH pose never depends on the pose the figure showed before.
static func prepared(player: AnimationPlayer, skeleton: Skeleton3D, bound: Bound, turn_udeg: int) -> Turn:
	var turns := bound.turns
	if not turns.has(turn_udeg):
		if turns.size() >= CONTACT_CACHE:
			turns.clear()
		var profile: Dictionary = bound.plan
		var bones: Array = bound.rest.bones
		skeleton.reset_bone_poses()
		Provider.seek(player, skeleton, "PIVOT_RIGHT" if turn_udeg > 0 else "PIVOT_LEFT", 0.0)
		var march: Dictionary = Provider.locals(player, skeleton, "MARCH",
			float(profile.march_phase) * player.get_animation("MARCH").length, binds_of(bound.rest))
		var turn: float = float(turn_udeg) / 1e6
		var horse_w: float = 1.0 / float(steps_for(turn, profile))
		var op: Dictionary = {"start_heading": 0.0, "end_heading": fposmod(turn, 360.0), "turn_degrees": turn,
			"duration": 1.0, "phase": 0.0, "entry_phase": float(profile.march_phase),
			"exit_phase": float(profile.march_phase)}
		var contacts: Dictionary = contacts_for(_Math.fk(bones, march), _Math.fk(bones, bound.stand),
			bound.patches, turn, profile)
		var made := Turn.new()
		made.march = march
		made.horse_w = horse_w
		made.rider_w = maxf(horse_w, float(profile.blend))
		made.op = op
		made.kernel = _Pivot.prepare(bound.rest, march, march, op, contacts)
		turns[turn_udeg] = made
	return turns[turn_udeg]


## The horse eases MARCH <-> stand over one step (a longer ease folds the fore legs against the
## planted hooves and tears the chest skin); the rider, whose sword swing read as a flick over one
## step, eases over at least PLAN.blend.
static func _blend(turn: Turn, bound: Bound, phase: float) -> Dictionary:
	var march: Dictionary = turn.march
	if phase <= 0.0 or phase >= 1.0:
		return march
	var stand: Dictionary = bound.stand
	var native: Dictionary = {}
	for name: String in march:
		var w: float = turn.rider_w if bound.riders.has(name) else turn.horse_w
		var t: float = clampf(minf(phase, 1.0 - phase) / w, 0.0, 1.0)
		native[name] = stand[name] if t == 1.0 else \
			(march[name] as Transform3D).interpolate_with(stand[name], t * t * (3.0 - 2.0 * t))
	return native


static func steps_for(turn_deg: float, profile: Dictionary) -> int:
	return maxi(2, ceili(absf(turn_deg) / float(profile.step_deg)))


## Hoof frames in the operation's START ground frame (skeleton space at phase 0). Step k spans
## [k, k + 1] / steps; hoof i of that step's order swings in its i-th quarter and lands on the stand
## turned by (k + 1) / steps of the turn — the last step on MARCH turned by the whole turn. Airborne
## hooves (lowest patch vertex above support_m at march_phase) lead the first step's order and close
## the last's; between, the installed order.
static func contacts_for(march_g: Dictionary, stand_g: Dictionary, hooves: Dictionary, turn_deg: float,
		profile: Dictionary) -> Dictionary:
	var air: Array[String] = []
	var planted: Array[String] = []
	for hoof: String in HOOVES:
		(planted if lowest(march_g, hooves[hoof]) <= float(profile.support_m) else air).append(hoof)
	var steps: int = steps_for(turn_deg, profile)
	var end_turn: Transform3D = Transform3D(Basis(TURN_AXIS, deg_to_rad(turn_deg)), Vector3.ZERO)
	var out: Dictionary = {}
	for hoof: String in HOOVES:
		var segments: Array = []
		var previous: Transform3D = march_g[hoof]
		var at: float = 0.0
		for step: int in steps:
			var order: Array = HOOVES
			if step == 0:
				order = air + planted
			elif step == steps - 1:
				order = planted + air
			var i: int = order.find(hoof)
			var start: float = (float(step) + float(i) * 0.25) / float(steps)
			var finish: float = start + 0.25 / float(steps)
			var target: Transform3D = end_turn * march_g[hoof] if step == steps - 1 else \
				Transform3D(Basis(TURN_AXIS, deg_to_rad(turn_deg * float(step + 1) / float(steps))), Vector3.ZERO) * stand_g[hoof]
			at = _step(segments, at, start, finish, previous, target, float(profile.lift_m), float(profile.lift_share))
			previous = target
		if at < 1.0:
			segments.append(_segment(at, 1.0, "stance", previous, previous))
		out[hoof] = {"offset": Transform3D.IDENTITY, "segments": segments}
	return out


## Append a stance up to `start`, then a two-part swing over [start, finish] through a point raised
## by at most lift (never more than `share` of the distance travelled). Returns the new end.
static func _step(segments: Array, at: float, start: float, finish: float, from: Transform3D, to: Transform3D,
		lift: float, share: float) -> float:
	if start > at:
		segments.append(_segment(at, start, "stance", from, from))
	var high: Transform3D = from.interpolate_with(to, 0.5)
	high.origin.y += minf(lift, share * from.origin.distance_to(to.origin))
	var mid: float = (start + finish) * 0.5
	segments.append(_segment(start, mid, "swing", from, high))
	segments.append(_segment(mid, finish, "swing", high, to))
	return finish


static func _segment(start: float, end: float, mode: String, from: Transform3D, to: Transform3D) -> Dictionary:
	return {"start": start, "end": end, "mode": mode, "from": from, "to": to, "from_derivative": _ZERO, "to_derivative": _ZERO}


## The bones from a hoof's shoulder or hip down to it.
static func _chain_names(hoof: String) -> Array:
	return _CHAINS[hoof.get_slice(".", 0)].map(func(part: String) -> String: return part + "." + hoof.get_slice(".", 1))


## Kernel rest from the installed skin (inverse binds) and the anatomical landmarks.
static func rest_of(skeleton: Skeleton3D, skin: Skin, landmarks: Dictionary) -> Dictionary:
	var binds: Dictionary = {}
	for i: int in skin.get_bind_count():
		binds[skin.get_bind_name(i)] = skin.get_bind_pose(i).affine_inverse()
	var bones: Array = []
	for i: int in skeleton.get_bone_count():
		var name: String = skeleton.get_bone_name(i)
		var parent: int = skeleton.get_bone_parent(i)
		var parent_name: String = "" if parent < 0 else skeleton.get_bone_name(parent)
		var mark: Dictionary = landmarks[name]
		var bind_xf: Transform3D = binds[name] if parent < 0 else binds[parent_name].affine_inverse() * binds[name]
		bones.append({"name": name, "parent": parent_name, "bind": bind_xf, "bind_global": binds[name],
			"head": mark.head, "tail": mark.tail})
	var chains: Dictionary = {}
	for hoof: String in HOOVES:
		chains[hoof] = {"bones": _chain_names(hoof)}
	return {"version": 1, "turn_axis": TURN_AXIS, "bones": bones, "chains": chains}


## Bone name -> its local at rest.
static func binds_of(rest: Dictionary) -> Dictionary:
	var out := {}
	for bone: Dictionary in rest.bones:
		out[bone.name] = bone.bind
	return out


## A hoof's patch: its body vertices (weight share over PLAN.patch_share on the hoof bone) within
## PLAN.patch_band_m of their lowest at rest, with their packed skin, bound to bone names. The
## surfaces are read once for all four hooves, and only a vertex that names the hoof is looked at.
static func patches(mesh: MeshInstance3D, profile: Dictionary) -> Dictionary:
	var names: Array[String] = []
	var binds: Array[Transform3D] = []
	for i: int in mesh.skin.get_bind_count():
		names.append(mesh.skin.get_bind_name(i))
		binds.append(mesh.skin.get_bind_pose(i))
	var surfaces: Array = range(mesh.mesh.get_surface_count()).map(mesh.mesh.surface_get_arrays)
	var out: Dictionary = {}
	for hoof: String in HOOVES:
		var hoof_bind: int = names.find(hoof)
		var rows: Array = []
		for arrays: Array in surfaces:
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			@warning_ignore("integer_division")
			var width: int = bones.size() / vertices.size()
			var at: int = bones.find(hoof_bind)
			while at >= 0:
				@warning_ignore("integer_division")
				var v: int = at / width
				var share: float = 0.0
				for k: int in range(v * width, (v + 1) * width):
					share += weights[k] if bones[k] == hoof_bind else 0.0
				if share > float(profile.patch_share):
					rows.append(_row(vertices[v], v * width, width, bones, weights, names, binds))
				at = bones.find(hoof_bind, (v + 1) * width)
		var low: float = INF
		for row: Dictionary in rows:
			low = minf(low, row.v.y)
		var band: float = float(profile.patch_band_m)
		out[hoof] = rows.filter(func(row: Dictionary) -> bool: return row.v.y <= low + band)
	return out


## A patch vertex with its packed skin: the `width` influences from `at`, those of no weight left out.
static func _row(vertex: Vector3, at: int, width: int, bones: PackedInt32Array, weights: PackedFloat32Array,
		names: Array[String], binds: Array[Transform3D]) -> Dictionary:
	var row: Dictionary = {"v": vertex, "bones": [], "weights": [], "binds": []}
	for k: int in range(at, at + width):
		if weights[k] != 0.0:
			row.bones.append(names[bones[k]])
			row.weights.append(weights[k])
			row.binds.append(binds[bones[k]])
	return row


## The lowest skinned patch vertex (skeleton space, y up) under bone globals.
static func lowest(globals: Dictionary, patch: Array) -> float:
	var low: float = INF
	for row: Dictionary in patch:
		var at: Vector3 = Vector3.ZERO
		for k: int in row.bones.size():
			at += (globals[row.bones[k]] * row.binds[k] * row.v) * float(row.weights[k])
		low = minf(low, at.y)
	return low


## The stand with every hoof lowered (or raised) by IK until its patch touches the seated plane;
## {} when a hoof has no patch or the IK fails.
static func seat(rest: Dictionary, stand: Dictionary, patch_map: Dictionary) -> Dictionary:
	var locals: Dictionary = stand.duplicate()
	for hoof: String in HOOVES:
		var chain: Dictionary = rest.chains[hoof]
		var parent: String = _Math.bone_named(rest.bones, chain.bones[0]).parent
		if patch_map[hoof].is_empty():
			return {}
		for i: int in 3:  # the hoof moves rigidly; the cannon-weighted rim needs a second look
			var globals: Dictionary = _Math.fk(rest.bones, locals)
			var drop: float = lowest(globals, patch_map[hoof])
			if absf(drop) < 1e-6:
				break
			var target: Transform3D = Transform3D(Basis.IDENTITY, Vector3(0.0, -drop, 0.0)) * globals[hoof]
			var solved: Map3DPivotPose = _Math.solve_chain(rest, chain, locals, target, globals[parent], Transform3D.IDENTITY, Transform3D.IDENTITY)
			if not solved.ok:
				return {}
			for name: String in chain.bones:
				locals[name] = solved.pose[name]
	return locals


## The rider: every bone below `root` (the saddle, which is the horse's), as a set.
static func riders(rest: Dictionary, root: String) -> Dictionary:
	var out: Dictionary = {}
	for bone: Dictionary in rest.bones:  # parents come before children
		if bone.parent == root or out.has(bone.parent):
			out[bone.name] = true
	return out


## The decoded plan at `path`, read once.
static func load_plan(path: String) -> Dictionary:
	if not _plans.has(path):
		_plans[path] = JSON.parse_string(FileAccess.get_file_as_string(path))
	return _plans[path]


## Bone landmarks in each bone's own bind frame: the head at its origin, the tail at the bind
## origin of its child along a hoof chain (so a chain is connected exactly), else one unit up its
## Y axis (a bone's length runs along +Y in the rig's export; unused off the legs).
static func landmarks_of(skeleton: Skeleton3D, skin: Skin) -> Dictionary:
	var binds: Dictionary = {}
	for i: int in skin.get_bind_count():
		binds[skin.get_bind_name(i)] = skin.get_bind_pose(i).affine_inverse()
	var chain_child: Dictionary = {}
	for hoof: String in HOOVES:
		var names: Array = _chain_names(hoof)
		for i: int in range(names.size() - 1):
			chain_child[names[i]] = names[i + 1]
	var out: Dictionary = {}
	for i: int in skeleton.get_bone_count():
		var name: String = skeleton.get_bone_name(i)
		var tail: Vector3 = Vector3.UP
		if chain_child.has(name):
			tail = (binds[name].affine_inverse() * binds[chain_child[name]]).origin
		out[name] = {"head": Vector3.ZERO, "tail": tail}
	return out


## The figure's body: its skinned mesh, the one PLAN.body names when it has several.
static func body_of(skeleton: Skeleton3D, profile: Dictionary) -> MeshInstance3D:
	var body: MeshInstance3D = null
	for node: MeshInstance3D in skeleton.find_children("*", "MeshInstance3D", true, false):
		if node.skin != null and node.mesh != null and node.mesh.get_surface_count() > 0 \
				and (body == null or node.name == profile.get("body", "")):
			body = node
	return body


## The rest, hoof patches and seated stand of this figure's model, and its prepared turns. Built once and kept on the model's mesh (meta
## BOUND): every figure of a model has the same mesh, skeleton and clips, so they share it, and it is
## freed with the mesh.
static func bind(player: AnimationPlayer, skeleton: Skeleton3D, plan_path: String) -> Bound:
	if skeleton.has_meta(BOUND):
		return skeleton.get_meta(BOUND)
	var profile: Dictionary = load_plan(plan_path)
	var body: MeshInstance3D = body_of(skeleton, profile)
	if body == null:
		return Bound.refused("mounted figure has no skinned body mesh")
	if not body.mesh.has_meta(BOUND):
		var marks: Dictionary = load(profile.landmarks).landmarks if profile.has("landmarks") \
			else landmarks_of(skeleton, body.skin)
		var rest: Dictionary = rest_of(skeleton, body.skin, marks)
		var hooves: Dictionary = patches(body, profile)
		skeleton.reset_bone_poses()  # the clips key only some channels: seek the stand from the rest pose
		var clip: String = profile.stand_clip
		var at: float = float(profile.march_phase) * player.get_animation(clip).length if clip == "MARCH" else 0.0
		var stand: Dictionary = seat(rest, Provider.locals(player, skeleton, clip, at, binds_of(rest)), hooves)
		if stand.is_empty():
			return Bound.refused("mounted stand could not be seated")
		var made := Bound.new()
		made.ok = true
		made.plan = profile
		made.rest = rest
		made.patches = hooves
		made.stand = stand
		made.riders = riders(rest, String(profile.rider_root))
		body.mesh.set_meta(BOUND, made)
	skeleton.set_meta(BOUND, body.mesh.get_meta(BOUND))
	return skeleton.get_meta(BOUND)
