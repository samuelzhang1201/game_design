class_name Map3DInfantryPivot
extends RefCounted
## Detached two-leg contact reconstruction; not a motion or contact policy.
## Locals are absolute parent-relative transforms, NOT Skeleton3D pose deltas.
## Model metres, Y-up. Entry-model anchors turn by inverse committed pack yaw.
## A pose maps every bone name to a positive invertible affine local Transform3D; its identifiers
## accept Godot-equivalent String/StringName keys.
## Rest joint lengths are measured in model space, not native parent offsets.
## Primary segment orientation retains authored twist and the rest stretch factor.
## Hip/knee orientation rejects near-antiparallel authored->solved segment axes
## (1+dot<=EPS); no arbitrary half-turn orientation is returned in that chart.
## Independent sole/toe orientations slerp, allowing heel/toe roll and MARCH flex.
## Binds are affine ankle->sole and toe->toe contact; their composed rest-model
## frames must be rigid. Targets, normals and diagnostics are rigid model frames.
## Binds are ankle->sole and toe->toe contact (+Y normals). The free contact point
## follows fixed rest foot/toe geometry and both supplied orientations. Only limb
## origins move; no body offset repairs a goal. Both physical contact frames must
## continue across interval boundaries within numerical EPS.
## Intervals partition [0,1], shared boundary selects next; phase 1 uses final end.
## Exactly matching MARCH phases bind the supplied contacts to this transition.
## Current yaw must match wrap(yaw0 + turn*phase) within 1e-6 udeg.
## Adjacent derived sole/toe target frames must match; no gap/overlap/teleport.
## Bend limits are radians (0 straight); no reach clamping or borrowed authored stretch.
## pole defines a REST bend reference, transported by the shortest rest-axis->goal-axis
## rotation. Bent knees reject zero rest hip->ankle axes, reference pole projection
## <=EPS, or near-antipodal axes (1+dot<=EPS). Straight knees need no bend plane.
## These leg-reference domains are distinct from committed body yaw/turn angles.
## Rest lengths are reconstructed even when authored landmark distances differ.
## Hands back a Solve; a refused one has no pose and no contacts.
## Contacts are current-model frames. Errors measure numerical reconstruction,
## not ground/skin slip; kind identifies the planted contact (or free swing).
## What the classes below cannot rule out (a range, an order, a name twice, a number that is not
## finite) is refused with its reason, never clamped.
## Uncontrolled authored locals (including upper body/gear) remain identical.
## No input mutation, scene/state lookup, clocks, accumulated phase, or body transform.

## The model at rest: its bones, parents first, and its two disjoint legs.
class Rest:
	var bones: Array[Bone] = []
	var legs: Array[Leg] = []

	## Bone name -> its local at rest.
	func pose() -> Dictionary:
		var out := {}
		for bone in bones:
			out[bone.name] = bone.local
		return out


class Bone:
	var name := ""
	var parent := ""  ## "" for a root
	var local := Transform3D.IDENTITY

	func _init(p_name: String, p_parent: String, p_local: Transform3D) -> void:
		name = p_name
		parent = p_parent
		local = p_local


## One leg by its bones, and how its knee may bend (radians, 0 straight).
class Leg:
	var hip := ""
	var knee := ""
	var ankle := ""
	var toe := ""
	var pole := Vector3.ZERO  ## the side the knee bends to, at rest
	var min_knee_rad := 0.0
	var max_knee_rad := PI
	## A lower-limb deform or twist bone -> the joint it follows: "hip", "knee", "ankle" or "toe". It
	## takes solved_segment * inverse(authored_segment) * authored_follower.
	var followers: Dictionary[String, String] = {}

	## The bone of `joint`; "" for a word that names none.
	func bone_of(joint: String) -> String:
		match joint:
			"hip": return hip
			"knee": return knee
			"ankle": return ankle
			"toe": return toe
		return ""


## The turn at one phase.
class Operation:
	var duration_q := 0  ## 1..1e6
	var phase := 0.0  ## 0..1
	var yaw0_udeg := 0  ## [0,360e6)
	var turn_udeg := 0  ## (-180e6,180e6], not 0
	var current_yaw_udeg := 0.0  ## [0,360e6)
	var march_entry_phase := 0.0  ## [0,1)
	var march_exit_phase := 0.0  ## [0,1)

	## The same turn at `p_phase`, its yaw with it.
	func at(p_phase: float) -> Operation:
		var out := Operation.new()
		out.duration_q = duration_q
		out.phase = p_phase
		out.yaw0_udeg = yaw0_udeg
		out.turn_udeg = turn_udeg
		out.current_yaw_udeg = fposmod(float(yaw0_udeg) + float(turn_udeg) * p_phase, float(REV))
		out.march_entry_phase = march_entry_phase
		out.march_exit_phase = march_exit_phase
		return out


## Where the feet are to stand through the turn, made for the MARCH phases it leaves and rejoins at.
class Goals:
	var march_entry_phase := 0.0
	var march_exit_phase := 0.0
	var legs: Dictionary[String, Foot] = {}  ## by the leg's hip


## One foot's goals: its contact frames on the ankle and the toe, and its intervals, which partition
## [0,1] in order.
class Foot:
	var sole_bind := Transform3D.IDENTITY
	var toe_bind := Transform3D.IDENTITY
	var intervals: Array[Interval] = []


## A foot from phase `t0` to `t1`, ENTRY-model goals: "stance" pins the sole's point, "toe_stance" the
## toe's (a planted point has equal ends), "swing" carries a free sole point.
class Interval:
	var t0 := 0.0
	var t1 := 0.0
	var kind := ""
	var point_from := Vector3.ZERO
	var point_to := Vector3.ZERO
	var sole_from := Basis.IDENTITY  ## these four are proper rotations
	var sole_to := Basis.IDENTITY
	var toe_from := Basis.IDENTITY
	var toe_to := Basis.IDENTITY

	func _init(p_t0: float, p_t1: float, p_kind: String, p_point_from: Vector3, p_point_to: Vector3,
			p_sole_from: Basis, p_sole_to: Basis, p_toe_from: Basis, p_toe_to: Basis) -> void:
		t0 = p_t0
		t1 = p_t1
		kind = p_kind
		point_from = p_point_from
		point_to = p_point_to
		sole_from = p_sole_from
		sole_to = p_sole_to
		toe_from = p_toe_from
		toe_to = p_toe_to


## The native poses a transition leaves and arrives at: complete absolute locals.
class Ends:
	var entry_pose: Dictionary = {}
	var exit_pose: Dictionary = {}

	func _init(p_entry: Dictionary, p_exit: Dictionary) -> void:
		entry_pose = p_entry
		exit_pose = p_exit


## Where a foot's bones go at one share of an interval, and the contact frames that puts there.
class Feet:
	var ankle := Transform3D.IDENTITY
	var toe := Transform3D.IDENTITY
	var sole_target := Transform3D.IDENTITY
	var toe_target := Transform3D.IDENTITY

	func _init(p_ankle: Transform3D, p_toe: Transform3D, foot: Foot) -> void:
		ankle = p_ankle
		toe = p_toe
		sole_target = ankle * foot.sole_bind
		toe_target = toe * foot.toe_bind


## A solved phase: its pose, and how each foot met its goal.
class Solve extends Map3DPivotPose:
	var contacts: Dictionary[String, Contact] = {}  ## by the leg's hip


## One leg as solved: where its foot stands against where it was to stand, model frames and metres.
class Contact:
	var kind := ""  ## the interval's
	var sole := Transform3D.IDENTITY
	var toe := Transform3D.IDENTITY
	var target_sole := Transform3D.IDENTITY
	var target_toe := Transform3D.IDENTITY
	var knee_rad := 0.0
	var upper_length := 0.0
	var lower_length := 0.0
	var sole_error := 0.0
	var toe_error := 0.0


const EPS: float = 0.00001 # Numerical validation, not the arm's contact policy.
const REV: int = 360000000
const HALF: int = 180000000

static func sample(rest: Rest, authored_pose: Dictionary,
		operation: Operation, contacts: Goals) -> Solve:
	return _solve(rest, authored_pose, operation, contacts, false)

## Native variable-geometry mode, one phase: `prepare_transition`, then `sample_prepared`.
## Contact rotations are proper polar frames; actual affine stretch/shear is retained.
static func sample_transition(rest: Rest, authored_pose: Dictionary,
		operation: Operation, contacts: Goals, transition: Ends) -> Solve:
	var error: String = prepare_transition(rest, operation, contacts, transition)
	if not error.is_empty():
		return _failure(error)
	return sample_prepared(rest, authored_pose, operation, contacts, transition)

## The phase-independent half: solves the native entry and exit themselves, since a turn whose ends
## are not reproduced would jump there. "" when it may be sampled at any phase, else the reason.
static func prepare_transition(rest: Rest, operation: Operation, contacts: Goals,
		transition: Ends) -> String:
	for endpoint: int in [0, 1]:
		var ref_pose: Dictionary = transition.entry_pose if endpoint == 0 else transition.exit_pose
		var solve_out := _solve(rest, ref_pose, operation.at(float(endpoint)), contacts, true)
		if not solve_out.ok:
			return solve_out.reason
		for name: String in ref_pose:
			if not near(solve_out.pose[name], ref_pose[name]):
				return "incompatible native endpoint: " + name
	return ""

## One phase of a transition `prepare_transition` passed, with the same rest, contacts and transition.
static func sample_prepared(rest: Rest, authored_pose: Dictionary, operation: Operation,
		contacts: Goals, transition: Ends) -> Solve:
	var result := _solve(rest, authored_pose, operation, contacts, true)
	if not result.ok:
		return result
	if operation.phase == 0.0 or operation.phase == 1.0:
		var ref_pose: Dictionary = transition.entry_pose if operation.phase == 0.0 else transition.exit_pose
		for name: String in ref_pose:
			if not near(authored_pose[name], ref_pose[name]):
				return _failure("current reference disagrees with native endpoint: " + name)
	return result

static func _solve(rest: Rest, authored_pose: Dictionary, operation: Operation,
		contacts: Goals, native: bool) -> Solve:
	var error: String = _validate(rest, authored_pose, operation, contacts, native)
	if not error.is_empty():
		return _failure(error)
	var bind_globals: Dictionary = _globals(rest.bones, rest.pose())
	var authored: Dictionary = _globals(rest.bones, authored_pose)
	var geometry: Dictionary = authored if native else bind_globals
	var desired: Dictionary = {}
	var solved_contacts: Dictionary[String, Contact] = {}
	var inverse_yaw: Transform3D = Transform3D(Basis(Vector3.UP,
		deg_to_rad(float(operation.turn_udeg) * operation.phase / 1000000.0)), Vector3.ZERO)
	for leg in rest.legs:
		var bind := contacts.legs[leg.hip]
		var interval := bind.intervals[-1]
		for candidate in bind.intervals:
			if operation.phase < candidate.t1:
				interval = candidate
				break
		var share: float = (operation.phase - interval.t0) / (interval.t1 - interval.t0)
		var feet := _native_feet(geometry[leg.ankle], geometry[leg.toe], bind,
			interval, share, inverse_yaw) if native else _feet(bind_globals[leg.ankle], bind_globals[leg.toe], bind,
			interval, share, inverse_yaw)
		if not _affine(feet.ankle) or not _affine(feet.toe) \
				or not _affine(feet.sole_target) or not _affine(feet.toe_target):
			return _failure("invalid contact targets: " + leg.hip)
		var ankle: Transform3D = feet.ankle
		var hip: Transform3D = authored[leg.hip]
		var upper: float = geometry[leg.hip].origin.distance_to(geometry[leg.knee].origin)
		var lower: float = geometry[leg.knee].origin.distance_to(geometry[leg.ankle].origin)
		if native:
			upper = _length64(geometry[leg.knee].origin - geometry[leg.hip].origin)
			lower = _length64(geometry[leg.ankle].origin - geometry[leg.knee].origin)
		var delta: Vector3 = ankle.origin - hip.origin
		var distance: float = _length64(delta) if native else delta.length()
		if not is_finite(distance) or distance <= 0.0 or distance > upper + lower \
				or distance < absf(upper - lower):
			return _failure("unreachable target: " + leg.hip)
		var cosine: float = (distance * distance - upper * upper - lower * lower) / (2.0 * upper * lower)
		# A rounding overflow is failure too, never an unreachable-target clamp.
		if not is_finite(cosine) or cosine < -1.0 or cosine > 1.0:
			return _failure("invalid joint geometry: " + leg.hip)
		var bend: float = acos(cosine)
		if bend < leg.min_knee_rad or bend > leg.max_knee_rad:
			return _failure("joint limit: " + leg.hip)
		var direction: Vector3 = delta / distance
		var along: float = (upper * upper - lower * lower + distance * distance) / (2.0 * distance)
		var height_squared: float = upper * upper - along * along
		if not is_finite(height_squared) or height_squared < 0.0:
			return _failure("invalid knee geometry: " + leg.hip)
		var plane: Vector3 = Vector3.ZERO
		if height_squared > 0.0:
			if native:
				var axis: Vector3 = geometry[leg.ankle].origin - geometry[leg.hip].origin
				if axis.length_squared() == 0.0:
					return _failure("undefined authored knee axis: " + leg.hip)
				var source_bend: Vector3 = geometry[leg.knee].origin - geometry[leg.hip].origin
				source_bend -= axis * source_bend.dot(axis) / axis.length_squared()
				plane = _knee_plane(axis, direction, source_bend)
			else:
				plane = _knee_plane(bind_globals[leg.ankle].origin - bind_globals[leg.hip].origin,
					direction, leg.pole)
			if plane == Vector3.ZERO:
				return _failure("undefined knee reference plane: " + leg.hip)
		var knee_point: Vector3 = hip.origin + direction * along + plane * sqrt(height_squared)
		desired[leg.hip] = Transform3D(_orient_native(authored[leg.hip],
			geometry[leg.knee].origin - geometry[leg.hip].origin, knee_point - hip.origin) if native else
			_orient(bind_globals[leg.hip], authored[leg.hip],
			bind_globals[leg.knee].origin - bind_globals[leg.hip].origin,
			knee_point - hip.origin), hip.origin)
		desired[leg.knee] = Transform3D(_orient_native(authored[leg.knee],
			geometry[leg.ankle].origin - geometry[leg.knee].origin, ankle.origin - knee_point) if native else
			_orient(bind_globals[leg.knee], authored[leg.knee],
			bind_globals[leg.ankle].origin - bind_globals[leg.knee].origin,
			ankle.origin - knee_point), knee_point)
		if desired[leg.hip].basis.determinant() <= 0.0 or desired[leg.knee].basis.determinant() <= 0.0:
			return _failure("undefined segment orientation: " + leg.hip)
		desired[leg.ankle] = ankle
		desired[leg.toe] = feet.toe
		for follower: String in leg.followers:
			var primary := leg.bone_of(leg.followers[follower])
			desired[follower] = desired[primary] * authored[primary].affine_inverse() * authored[follower]
		var goal := Contact.new()
		goal.kind = interval.kind
		goal.target_sole = feet.sole_target
		goal.target_toe = feet.toe_target
		goal.knee_rad = bend
		goal.upper_length = upper
		goal.lower_length = lower
		solved_contacts[leg.hip] = goal
	# Native ARP deform joints can be siblings. Convert model targets in parent order.
	var pose: Dictionary = authored_pose.duplicate(true)
	var globals: Dictionary = {}
	for bone in rest.bones:
		var parent: Transform3D = Transform3D.IDENTITY if bone.parent.is_empty() else globals[bone.parent]
		if desired.has(bone.name):
			pose[bone.name] = parent.affine_inverse() * desired[bone.name]
		globals[bone.name] = parent * pose[bone.name]
		if not _affine(pose[bone.name]) or not _affine(globals[bone.name]):
			return _failure("invalid solved transform: " + bone.name)
	for leg in rest.legs:
		var bind := contacts.legs[leg.hip]
		var d := solved_contacts[leg.hip]
		var sole: Transform3D = globals[leg.ankle] * bind.sole_bind
		var toe: Transform3D = globals[leg.toe] * bind.toe_bind
		var sole_error: float = sole.origin.distance_to(d.target_sole.origin)
		var toe_error: float = toe.origin.distance_to(d.target_toe.origin)
		var upper: float = globals[leg.hip].origin.distance_to(globals[leg.knee].origin)
		var lower: float = globals[leg.knee].origin.distance_to(globals[leg.ankle].origin)
		var toe_length: float = geometry[leg.ankle].origin.distance_to(geometry[leg.toe].origin)
		if (not native and (not _rigid(sole) or not _rigid(toe))) or not near(sole, d.target_sole) \
				or not near(toe, d.target_toe) or not is_finite(sole_error) or not is_finite(toe_error) \
				or absf(upper - d.upper_length) > EPS or absf(lower - d.lower_length) > EPS \
				or absf(globals[leg.ankle].origin.distance_to(globals[leg.toe].origin) - toe_length) > EPS:
			return _failure("contact reconstruction failed: " + leg.hip)
		d.sole = sole
		d.toe = toe
		d.sole_error = sole_error
		d.toe_error = toe_error
		d.upper_length = upper
		d.lower_length = lower
	var out := Solve.new()
	out.ok = true
	out.pose = pose
	out.contacts = solved_contacts
	return out

static func _validate(rest: Rest, pose: Dictionary, op: Operation, contacts: Goals,
		native: bool = false) -> String:
	if rest.legs.size() != 2 or rest.bones.is_empty():
		return "no bones or not two legs"
	var bones: Dictionary[String, Bone] = {}
	for bone in rest.bones:
		if bone.name.is_empty() or bones.has(bone.name) \
				or (not bone.parent.is_empty() and not bones.has(bone.parent)) \
				or not _affine(bone.local):
			return "invalid bone bind/order"
		bones[bone.name] = bone
	if not _keys(pose, bones.keys()):
		return "incomplete authored pose"
	for value: Variant in pose.values():
		if not _affine(value):
			return "invalid authored transform"
	var bind_globals: Dictionary = _globals(rest.bones, rest.pose())
	var authored_globals: Dictionary = _globals(rest.bones, pose)
	for name: String in bones:
		if not _affine(bind_globals[name]) or not _affine(authored_globals[name]):
			return "nonfinite or singular composed transform"
	var used: Dictionary[String, String] = {}  # a leg's bone -> that leg's hip
	for leg in rest.legs:
		if not leg.pole.is_finite() or not is_finite(leg.pole.length()) \
				or leg.pole.length() <= 0.0 or not _float_range(leg.min_knee_rad, 0.0, PI) \
				or not _float_range(leg.max_knee_rad, leg.min_knee_rad, PI):
			return "invalid knee pole/limits"
		for name: String in [leg.hip, leg.knee, leg.ankle, leg.toe]:
			if not bones.has(name) or used.has(name):
				return "missing or duplicate leg bone"
			used[name] = leg.hip
		for pair: Array in [[leg.hip, leg.knee], [leg.knee, leg.ankle], [leg.ankle, leg.toe]]:
			var length: float = bind_globals[pair[0]].origin.distance_to(bind_globals[pair[1]].origin)
			if not is_finite(length) or length <= 0.0:
				return "invalid rest joint length"
			if native:
				length = authored_globals[pair[0]].origin.distance_to(authored_globals[pair[1]].origin)
				if not is_finite(length) or length <= 0.0:
					return "invalid authored joint length"
		for name in leg.followers:
			if not bones.has(name) or used.has(name) or leg.bone_of(leg.followers[name]).is_empty():
				return "invalid or duplicate follower binding"
			used[name] = leg.hip
	for name: String in used:
		var parent: String = bones[name].parent
		while not parent.is_empty():
			if used.has(parent) and used[parent] != used[name]:
				return "overlapping leg ancestors"
			parent = bones[parent].parent
	if op.duration_q < 1 or op.duration_q > 1000000 \
			or op.yaw0_udeg < 0 or op.yaw0_udeg >= REV \
			or op.turn_udeg <= -HALF or op.turn_udeg > HALF or op.turn_udeg == 0 \
			or not _float_range(op.phase, 0.0, 1.0) \
			or not _float_range(op.current_yaw_udeg, 0.0, float(REV)) or op.current_yaw_udeg >= REV \
			or not _phase(op.march_entry_phase) or not _phase(op.march_exit_phase):
		return "invalid operation range"
	var expected: float = fposmod(float(op.yaw0_udeg) + float(op.turn_udeg) * op.phase, float(REV))
	var yaw_error: float = absf(fposmod(op.current_yaw_udeg - expected + HALF, float(REV)) - HALF)
	if yaw_error > 0.000001:
		return "current yaw disagrees with committed phase"
	if contacts.march_entry_phase != op.march_entry_phase or contacts.march_exit_phase != op.march_exit_phase \
			or not _keys(contacts.legs, [rest.legs[0].hip, rest.legs[1].hip]):
		return "contacts of another turn or other legs"
	for leg in rest.legs:
		var foot := contacts.legs[leg.hip]
		if not _affine(foot.sole_bind) or not _affine(foot.toe_bind) or foot.intervals.is_empty():
			return "invalid contact bind"
		if not _rigid(bind_globals[leg.ankle] * foot.sole_bind) \
				or not _rigid(bind_globals[leg.toe] * foot.toe_bind):
			return "contact bind is not a rigid model frame"
		var end: float = 0.0
		var previous: Feet
		for item in foot.intervals:
			if not _float_range(item.t0, 0.0, 1.0) or not _float_range(item.t1, 0.0, 1.0) \
					or item.t0 != end or item.t1 <= item.t0 \
					or item.kind not in ["stance", "toe_stance", "swing"] \
					or not item.point_from.is_finite() or not item.point_to.is_finite() \
					or not _rotation(item.sole_from) or not _rotation(item.sole_to) \
					or not _rotation(item.toe_from) or not _rotation(item.toe_to):
				return "invalid contact interval"
			if item.kind != "swing" and item.point_from != item.point_to:
				return "moving stance anchor"
			var first := _native_feet(authored_globals[leg.ankle], authored_globals[leg.toe],
				foot, item, 0.0, Transform3D.IDENTITY) if native else _feet(bind_globals[leg.ankle], bind_globals[leg.toe],
				foot, item, 0.0, Transform3D.IDENTITY)
			var last := _native_feet(authored_globals[leg.ankle], authored_globals[leg.toe],
				foot, item, 1.0, Transform3D.IDENTITY) if native else _feet(bind_globals[leg.ankle], bind_globals[leg.toe],
				foot, item, 1.0, Transform3D.IDENTITY)
			for targets: Feet in [first, last]:
				if not _affine(targets.ankle) or not _affine(targets.toe) \
						or not _affine(targets.sole_target) or not _affine(targets.toe_target) \
						or (not native and (not _rigid(targets.sole_target) or not _rigid(targets.toe_target))):
					return "invalid endpoint contact targets"
			if previous != null and (not near(previous.sole_target, first.sole_target) \
					or not near(previous.toe_target, first.toe_target)):
				return "discontinuous contact intervals"
			end = item.t1
			previous = last
		if end != 1.0:
			return "incomplete contact intervals"
	return ""

static func _feet(ankle_rest: Transform3D, toe_rest: Transform3D, bind: Foot,
		interval: Interval, share: float, inverse_yaw: Transform3D) -> Feet:
	var point: Vector3 = inverse_yaw * interval.point_from.lerp(interval.point_to, share)
	var sole_basis: Basis = inverse_yaw.basis * interval.sole_from.slerp(interval.sole_to, share)
	var toe_basis: Basis = inverse_yaw.basis * interval.toe_from.slerp(interval.toe_to, share)
	var ankle: Transform3D = Transform3D(sole_basis * bind.sole_bind.basis.inverse(), Vector3.ZERO)
	var toe: Transform3D = Transform3D(toe_basis * bind.toe_bind.basis.inverse(), Vector3.ZERO)
	var offset: Vector3 = ankle.basis * ankle_rest.basis.inverse() * (toe_rest.origin - ankle_rest.origin)
	if interval.kind == "toe_stance":
		toe.origin = point - toe.basis * bind.toe_bind.origin
		ankle.origin = toe.origin - offset
	else:
		ankle.origin = point - ankle.basis * bind.sole_bind.origin
		toe.origin = ankle.origin + offset
	return Feet.new(ankle, toe, bind)

# Vector3.length rounds to real_t before the near-straight triangle subtraction.
static func _length64(vector: Vector3) -> float:
	var x: float = vector.x
	var y: float = vector.y
	var z: float = vector.z
	return sqrt(x * x + y * y + z * z)

# Newton polar decomposition retains shear separately from the proper contact rotation.
static func _polar(basis: Basis) -> Basis:
	var value: Basis = basis
	for i: int in range(24):
		if not value.is_finite() or value.determinant() <= 0.0:
			break
		var inverse: Basis = value.inverse().transposed()
		value = Basis((value.x + inverse.x) * 0.5, (value.y + inverse.y) * 0.5, (value.z + inverse.z) * 0.5)
		if _rotation(value):
			return value
	return Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)

static func _native_feet(ankle_source: Transform3D, toe_source: Transform3D, bind: Foot,
		interval: Interval, share: float, inverse_yaw: Transform3D) -> Feet:
	var sole_rotation: Basis = _polar((ankle_source * bind.sole_bind).basis)
	var toe_rotation: Basis = _polar((toe_source * bind.toe_bind).basis)
	var sole_delta: Basis = inverse_yaw.basis * interval.sole_from.slerp(interval.sole_to, share) * sole_rotation.transposed()
	var toe_delta: Basis = inverse_yaw.basis * interval.toe_from.slerp(interval.toe_to, share) * toe_rotation.transposed()
	var ankle: Transform3D = Transform3D(sole_delta * ankle_source.basis, Vector3.ZERO)
	var toe: Transform3D = Transform3D(toe_delta * toe_source.basis, Vector3.ZERO)
	var point: Vector3 = inverse_yaw * interval.point_from.lerp(interval.point_to, share)
	var offset: Vector3 = sole_delta * (toe_source.origin - ankle_source.origin)
	if interval.kind == "toe_stance":
		toe.origin = point - toe.basis * bind.toe_bind.origin
		ankle.origin = toe.origin - offset
	else:
		ankle.origin = point - ankle.basis * bind.sole_bind.origin
		toe.origin = ankle.origin + offset
	return Feet.new(ankle, toe, bind)

static func _orient_native(authored: Transform3D, source_segment: Vector3, target_segment: Vector3) -> Basis:
	var source: Vector3 = source_segment.normalized()
	var target: Vector3 = target_segment.normalized()
	var cosine: float = source.dot(target)
	if 1.0 + cosine <= EPS:
		return Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	var cross: Vector3 = source.cross(target)
	var aim: Basis = Basis.IDENTITY if cross.length_squared() == 0.0 else \
		Basis(cross.normalized(), atan2(cross.length(), cosine))
	return aim * authored.basis

static func _rotation(value: Basis) -> bool:
	return _rigid(Transform3D(value, Vector3.ZERO))

static func near(a: Transform3D, b: Transform3D) -> bool:
	return a.origin.distance_to(b.origin) <= EPS and a.basis.x.distance_to(b.basis.x) <= EPS \
		and a.basis.y.distance_to(b.basis.y) <= EPS and a.basis.z.distance_to(b.basis.z) <= EPS

static func _keys(value: Dictionary, keys: Array) -> bool:
	if value.size() != keys.size():
		return false
	for key: Variant in keys:
		if not value.has(key):
			return false
	return true

static func _float_range(value: float, low: float, high: float) -> bool:
	return is_finite(value) and value >= low and value <= high

static func _phase(value: float) -> bool:
	return _float_range(value, 0.0, 1.0) and value < 1.0

static func _affine(value: Variant) -> bool:
	return value is Transform3D and value.is_finite() and is_finite(value.basis.determinant()) \
		and value.basis.determinant() > 0.0 and value.affine_inverse().is_finite()

static func _rigid(value: Transform3D) -> bool:
	if not value.is_finite():
		return false
	var b: Basis = value.basis
	return absf(b.x.length_squared() - 1.0) <= EPS and absf(b.y.length_squared() - 1.0) <= EPS \
		and absf(b.z.length_squared() - 1.0) <= EPS and absf(b.x.dot(b.y)) <= EPS \
		and absf(b.y.dot(b.z)) <= EPS and absf(b.z.dot(b.x)) <= EPS and absf(b.determinant() - 1.0) <= EPS

static func _globals(bones: Array[Bone], pose: Dictionary) -> Dictionary:
	var result: Dictionary = {}
	for bone in bones:
		result[bone.name] = pose[bone.name] if bone.parent.is_empty() else result[bone.parent] * pose[bone.name]
	return result

static func _knee_plane(rest_axis: Vector3, direction: Vector3, pole: Vector3) -> Vector3:
	var rest_length: float = rest_axis.length()
	if not is_finite(rest_length) or rest_length <= 0.0:
		return Vector3.ZERO
	var ref_axis: Vector3 = rest_axis / rest_length
	var pole_unit: Vector3 = pole.normalized()
	var bend: Vector3 = pole_unit - ref_axis * pole_unit.dot(ref_axis)
	var cosine: float = ref_axis.dot(direction)
	if bend.length_squared() <= EPS * EPS or 1.0 + cosine <= EPS:
		return Vector3.ZERO
	# Transport the bind bend; projecting against the moving axis would flip its sign.
	var cross: Vector3 = ref_axis.cross(direction)
	var rotation: Basis = Basis(Quaternion(cross.x, cross.y, cross.z, 1.0 + cosine).normalized())
	var plane: Vector3 = rotation * bend.normalized()
	plane -= direction * plane.dot(direction)
	if not plane.is_finite() or plane.length_squared() <= EPS * EPS:
		return Vector3.ZERO
	return plane.normalized()

static func _orient(rest: Transform3D, authored: Transform3D, rest_segment: Vector3,
		target_segment: Vector3) -> Basis:
	var rotation: Basis = authored.basis.orthonormalized() * rest.basis.orthonormalized().transposed()
	var source: Vector3 = (rotation * rest_segment).normalized()
	var target: Vector3 = target_segment.normalized()
	var cosine: float = source.dot(target)
	if 1.0 + cosine <= EPS:
		return Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO)
	var cross: Vector3 = source.cross(target)
	var aim: Basis = Basis.IDENTITY if cross.length_squared() == 0.0 else \
		Basis(cross.normalized(), atan2(cross.length(), cosine))
	return aim * rotation * rest.basis

static func _failure(reason: String) -> Solve:
	var out := Solve.new()
	out.reason = reason
	return out
