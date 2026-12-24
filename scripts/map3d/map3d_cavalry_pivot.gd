class_name Map3DCavalryPivot
extends RefCounted
## Pure presentation-space limb reconstruction. No animation, clock or state lookup.
## prepare and sample_prepared accept raw Variants so malformed callers receive an atomic diagnostic.
## rest = {version:1, turn_axis:unit Vector3, bones:[{name:String,parent:String,
## bind:Transform3D,bind_global:Transform3D,head:Vector3,tail:Vector3}], chains:{hoof:{bones:[String]}}}.
## No anatomical limit is checked: none is known for these rigs.
## Bones are topological; parent="" denotes the single root. Bind and anatomical
## landmarks must come from the immutable source, never a posed replacement.
## bind_global is the independently retained full inverse-bind reference; FK of
## bind must match it, including twist/shear. Never regenerate it from a pose.
## Native full affine locals are distinct: authored_pose={locals,entry,exit},
## each an exact bone-name -> Transform3D dictionary. Native continuity and
## source provenance are caller preconditions this seam does not check.
## operation={start_heading,end_heading,turn_degrees,duration,phase,entry_phase,
## exit_phase}: floats; degrees [0,360), shortest turn (-180,180] (+180 tie),
## seconds >0, phase [0,1], native phases [0,1). No input is retimed or clamped.
## contacts={each hoof:{offset:Transform3D,segments:[{start,end,mode,from,to,
## from_derivative,to_derivative}]}}. Segments partition [0,1], C1 in full affine
## value and phase derivative. mode is stance (constant) or swing. Transforms
## name the full sole frame in the operation's fixed START ground frame; offset
## names that measured frame relative to the hoof. Swing uses Hermite position
## and polar stretch, and exponential-coordinate SO(3) Hermite rotation. Thus
## 180-degree interiors stay invertible, with the declared endpoint derivatives.
## Output: a Map3DPivotPose; a refusal's pose is empty, a success copies EVERY
## local. Only the 18 listed limb/hoof bases may rotate; native local origins
## and stretch/shear remain unchanged. Other locals pass through exactly.
## This numerical seam does not judge native-window art, skin/sole or envelopes.

## A turn whose phase-independent half is done (prepare), or why it was refused. It keeps what it was
## made from by reference.
class Prepared:
	var ok := false
	var reason := ""
	var rest: Dictionary = {}
	var entry: Dictionary = {}
	var exit: Dictionary = {}
	var turn_degrees := 0.0
	var contacts: Dictionary = {}

	static func refused(p_reason: String) -> Prepared:
		var out := Prepared.new()
		out.reason = p_reason
		return out


const _Math: GDScript = preload("res://scripts/map3d/map3d_cavalry_pivot_math.gd")
# Storage roundoff for a normalized float32 Vector3, not a contact tolerance.
const _UNIT_ROUNDOFF: float = 8.0 * 0.00000011920928955078125
const _HOOVES: Array[String] = ["FrontHoof.L", "FrontHoof.R", "HindHoof.L", "HindHoof.R"]
const _OP_KEYS: Array[String] = ["start_heading", "end_heading", "turn_degrees", "duration", "phase", "entry_phase", "exit_phase"]
const _SEGMENT_KEYS: Array[String] = ["start", "end", "mode", "from", "to", "from_derivative", "to_derivative"]


## The phase-independent half of a turn, done once: validates the rest, the entry and exit poses, the
## operation and the contacts, for `sample_prepared`. The caller must not mutate any input afterwards.
static func prepare(rest: Variant, entry: Variant, exit: Variant, operation: Variant, contacts: Variant) -> Prepared:
	if not _Math.all_finite(rest) or not _Math.all_finite(entry) or not _Math.all_finite(exit) or not _Math.all_finite(operation) or not _Math.all_finite(contacts):
		return Prepared.refused("nonfinite_or_raw_type")
	if not _keys(rest, ["version", "turn_axis", "bones", "chains"]) or not _keys(operation, _OP_KEYS) or not _keys(contacts, _HOOVES):
		return Prepared.refused("schema")
	var reason: String = _validate_rest(rest)
	if reason != "":
		return Prepared.refused(reason)
	reason = _validate_operation(operation)
	if reason != "":
		return Prepared.refused(reason)
	for key: String in ["entry", "exit"]:
		reason = _validate_pose(rest, entry if key == "entry" else exit)
		if reason != "":
			return Prepared.refused(key + ":" + reason)
	reason = _validate_contacts(rest, entry, exit, operation.turn_degrees, contacts)
	if reason != "":
		return Prepared.refused(reason)
	var out := Prepared.new()
	out.ok = true
	out.rest = rest
	out.entry = entry
	out.exit = exit
	out.turn_degrees = operation.turn_degrees
	out.contacts = contacts
	return out


## One phase of a prepared turn: validates what changes with the phase (the operation, the authored
## locals and their endpoint identity), then solves every hoof.
static func sample_prepared(prepared: Prepared, locals: Variant, operation: Variant) -> Map3DPivotPose:
	if not prepared.ok:
		return Map3DPivotPose.refused("unprepared")
	if not _Math.all_finite(locals) or not _Math.all_finite(operation):
		return Map3DPivotPose.refused("nonfinite_or_raw_type")
	if not _keys(operation, _OP_KEYS):
		return Map3DPivotPose.refused("schema")
	if operation.turn_degrees != prepared.turn_degrees:
		return Map3DPivotPose.refused("prepared_turn_mismatch")
	var reason: String = _validate_operation(operation)
	if reason != "":
		return Map3DPivotPose.refused(reason)
	reason = _validate_pose(prepared.rest, locals)
	if reason != "":
		return Map3DPivotPose.refused("locals:" + reason)
	if operation.phase == 0.0 and locals != prepared.entry:
		return Map3DPivotPose.refused("entry_pose_mismatch")
	if operation.phase == 1.0 and locals != prepared.exit:
		return Map3DPivotPose.refused("exit_pose_mismatch")
	return _solve_all(prepared.rest, locals, operation, prepared.contacts)


## Every hoof's contact valid and meeting the native entry and the turned native exit.
static func _validate_contacts(rest: Dictionary, entry_pose: Dictionary, exit_pose: Dictionary, turn_degrees: float,
		contacts: Dictionary) -> String:
	var entry: Dictionary = _Math.fk(rest.bones, entry_pose)
	var exit: Dictionary = _Math.fk(rest.bones, exit_pose)
	var turn_end: Transform3D = Transform3D(Basis(rest.turn_axis, deg_to_rad(turn_degrees)), Vector3.ZERO)
	for hoof: String in _HOOVES:
		var reason: String = _validate_contact(contacts[hoof])
		if reason != "":
			return hoof + ":" + reason
		var segments: Array = contacts[hoof].segments
		if not _Math.is_close(segments[0].from, entry[hoof] * contacts[hoof].offset) or not _Math.is_close(segments[-1].to, turn_end * exit[hoof] * contacts[hoof].offset):
			return hoof + ":incompatible_native_endpoint"
	return ""


static func _solve_all(rest: Dictionary, authored: Dictionary, operation: Dictionary, contacts: Dictionary) -> Map3DPivotPose:
	var locals: Dictionary = authored.duplicate(true)
	var globals: Dictionary = _Math.fk(rest.bones, locals)
	var turn: Transform3D = Transform3D(Basis(rest.turn_axis, deg_to_rad(operation.turn_degrees * operation.phase)), Vector3.ZERO)
	for hoof: String in _HOOVES:
		var contact: Dictionary = contacts[hoof]
		var curve: Dictionary = _Math.contact_at(contact, operation.phase, rest.turn_axis)
		if not curve.ok:
			return Map3DPivotPose.refused(hoof + ":" + curve.reason)
		var chain: Dictionary = rest.chains[hoof]
		var first: Dictionary = _Math.bone_named(rest.bones, chain.bones[0])
		var attachment: Vector3 = globals[first.name] * first.head
		var parent: String = first.parent
		var solved: Map3DPivotPose = _Math.solve_chain(rest, chain, locals, curve.value, globals[parent], turn, contact.offset)
		if not solved.ok:
			return Map3DPivotPose.refused(hoof + ":" + solved.reason)
		for name: String in chain.bones:
			locals[name] = solved.pose[name]
		globals = _Math.fk(rest.bones, locals)
		if (globals[first.name] * first.head).distance_to(attachment) > _Math.EPS:
			return Map3DPivotPose.refused(hoof + ":attachment_residual")
		if not _Math.is_close(turn * globals[hoof] * contact.offset, curve.value):
			return Map3DPivotPose.refused(hoof + ":contact_residual")
	var reason: String = _validate_pose(rest, locals)
	if reason != "":
		return Map3DPivotPose.refused("solved:" + reason)
	# Compatible endpoints must keep every bit of their native skin matrices.
	if operation.phase == 0.0 or operation.phase == 1.0:
		if locals != authored:
			return Map3DPivotPose.refused("native_endpoint_requires_correction")
	return Map3DPivotPose.of(locals)


static func _keys(value: Variant, keys: Array) -> bool:
	if not value is Dictionary or value.size() != keys.size():
		return false
	for key: Variant in value:
		if not key is String or not key in keys:
			return false
	return true


static func _unit(value: Vector3) -> bool:
	return absf(value.length_squared() - 1.0) <= _UNIT_ROUNDOFF


static func _validate_rest(rest: Dictionary) -> String:
	if typeof(rest.version) != TYPE_INT or rest.version != 1 or not rest.turn_axis is Vector3 or not _unit(rest.turn_axis) or not rest.bones is Array or not _keys(rest.chains, _HOOVES):
		return "rest_schema"
	var seen: Dictionary = {}
	var roots: int = 0
	for bone: Variant in rest.bones:
		if not _keys(bone, ["name", "parent", "bind", "bind_global", "head", "tail"]):
			return "bone_schema"
		if not bone.name is String or bone.name == "" or seen.has(bone.name) or not bone.parent is String or not _Math.is_affine(bone.bind) or not _Math.is_affine(bone.bind_global) or not bone.head is Vector3 or not bone.tail is Vector3 or bone.head == bone.tail:
			return "bone_data"
		if bone.parent == "":
			roots += 1
		elif not seen.has(bone.parent):
			return "hierarchy"
		seen[bone.name] = bone
	if roots != 1:
		return "hierarchy_root"
	var bind_locals: Dictionary = {}
	for bone: Dictionary in rest.bones:
		bind_locals[bone.name] = bone.bind
	var bind_globals: Dictionary = _Math.fk(rest.bones, bind_locals)
	for bone: Dictionary in rest.bones:
		var global: Transform3D = bind_globals[bone.name]
		if not _Math.all_finite(global) or not _Math.is_affine(global):
			return "bind_global_affine"
		if not _Math.is_close(global, bone.bind_global):
			return "bind_global_mismatch"
	for hoof: String in _HOOVES:
		var chain: Variant = rest.chains[hoof]
		if not _keys(chain, ["bones"]):
			return "chain_schema"
		var expected: Array[String] = _names(hoof)
		if not chain.bones is Array or chain.bones != expected:
			return "chain_data"
		for i: int in expected.size():
			var name: String = expected[i]
			if not seen.has(name):
				return "chain_bone"
			if i == 0 and not seen.has(seen[name].parent):
				return "chain_parent"
			if i > 0:
				if seen[name].parent != expected[i - 1] or (seen[name].bind * seen[name].head).distance_to(seen[expected[i - 1]].tail) > _Math.EPS:
					return "bind_anatomical_connectivity"
	return ""


static func _names(hoof: String) -> Array[String]:
	var suffix: String = hoof.right(2)
	if hoof.begins_with("Front"):
		return ["FrontScapula" + suffix, "FrontUpperArm" + suffix, "FrontForearm" + suffix, "FrontCannon" + suffix, "FrontHoof" + suffix]
	return ["HindThigh" + suffix, "HindShin" + suffix, "HindCannon" + suffix, "HindHoof" + suffix]


static func _validate_operation(op: Dictionary) -> String:
	for key: String in _OP_KEYS:
		if typeof(op[key]) != TYPE_FLOAT:
			return "operation_type"
	if op.start_heading < 0.0 or op.start_heading >= 360.0 or op.end_heading < 0.0 or op.end_heading >= 360.0 or op.turn_degrees <= -180.0 or op.turn_degrees > 180.0 or op.duration <= 0.0 or op.phase < 0.0 or op.phase > 1.0 or op.entry_phase < 0.0 or op.entry_phase >= 1.0 or op.exit_phase < 0.0 or op.exit_phase >= 1.0:
		return "operation_domain"
	# Preserve small signed differences without a cancelling +360/-360 round trip.
	var expected: float = op.end_heading - op.start_heading
	if expected > 180.0:
		expected -= 360.0
	elif expected <= -180.0:
		expected += 360.0
	# Subtraction roundoff can choose either sign at the canonical +180 tie.
	if op.turn_degrees == 180.0:
		expected = absf(expected)
	var roundoff: float = 8.0 * 2.220446049250313e-16 * maxf(1.0, maxf(op.start_heading, op.end_heading))
	if signf(expected) != signf(op.turn_degrees) or absf(expected - op.turn_degrees) > roundoff:
		return "signed_shortest_turn"
	return ""


static func _validate_pose(rest: Dictionary, pose: Variant) -> String:
	if not pose is Dictionary or pose.size() != rest.bones.size():
		return "pose_schema"
	for bone: Dictionary in rest.bones:
		if not pose.has(bone.name) or not _Math.is_affine(pose[bone.name]):
			return "pose_affine"
	var globals: Dictionary = _Math.fk(rest.bones, pose)
	for global: Transform3D in globals.values():
		if not _Math.all_finite(global) or not _Math.is_affine(global):
			return "pose_global_affine"
	for hoof: String in _HOOVES:
		var chain: Dictionary = rest.chains[hoof]
		for i: int in range(1, chain.bones.size()):
			var bone: Dictionary = _Math.bone_named(rest.bones, chain.bones[i])
			var parent: Dictionary = _Math.bone_named(rest.bones, chain.bones[i - 1])
			var head: Vector3 = globals[bone.name] * bone.head
			var tail: Vector3 = globals[parent.name] * parent.tail
			if not head.is_finite() or not tail.is_finite() or (pose[bone.name] * bone.head).distance_to(parent.tail) > _Math.EPS or head.distance_to(tail) > _Math.EPS:
				return "native_anatomical_connectivity"
	return ""


static func _validate_contact(contact: Variant) -> String:
	if not _keys(contact, ["offset", "segments"]) or not _Math.is_affine(contact.offset) or not contact.segments is Array or contact.segments.is_empty():
		return "contact_schema"
	var previous: Dictionary = {}
	for segment: Variant in contact.segments:
		if not _keys(segment, _SEGMENT_KEYS):
			return "segment_schema"
		if typeof(segment.start) != TYPE_FLOAT or typeof(segment.end) != TYPE_FLOAT or segment.start < 0.0 or segment.end > 1.0 or segment.start >= segment.end or not segment.mode is String or not segment.mode in ["stance", "swing"] or not _Math.is_affine(segment.from) or not _Math.is_affine(segment.to) or not segment.from_derivative is Transform3D or not segment.to_derivative is Transform3D:
			return "segment_data"
		if signf(segment.from.basis.determinant()) != signf(segment.to.basis.determinant()):
			return "affine_parity_change"
		if previous.is_empty():
			if segment.start != 0.0:
				return "contact_partition"
		elif segment.start != previous.end or not _Math.is_close(segment.from, previous.to) or not _Math.is_close(segment.from_derivative, previous.to_derivative):
			return "contact_C1_boundary"
		if segment.mode == "stance" and (segment.from != segment.to or not _Math.is_zero(segment.from_derivative) or not _Math.is_zero(segment.to_derivative)):
			return "stance_not_constant"
		previous = segment
	if previous.end != 1.0:
		return "contact_partition"
	return ""
