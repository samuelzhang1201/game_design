class_name Map3DCavalryPivot
extends RefCounted
## Pure presentation-space limb reconstruction. No animation, clock or state lookup.
## Bind and anatomical landmarks (Map3DCavalryRig) must come from the immutable source, never a
## posed replacement. No anatomical limit is checked: none is known for these rigs.
## What the classes cannot rule out (a range, an order, a number that is not finite) is refused with
## its reason, never clamped.
## Native full affine locals are distinct: the authored locals, the entry and the exit are
## each an exact bone-name -> Transform3D dictionary. Native continuity and
## source provenance are caller preconditions this seam does not check.
## Contacts, one for each hoof, are C1 in full affine value and phase derivative. Transforms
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
	var rest: Map3DCavalryRig
	var entry: Dictionary = {}
	var exit: Dictionary = {}
	var turn_degrees := 0.0
	var contacts: Dictionary[String, Map3DCavalryRig.Contact] = {}  ## by hoof

	static func refused(p_reason: String) -> Prepared:
		var out := Prepared.new()
		out.reason = p_reason
		return out


## The turn at one phase.
class Operation:
	var start_heading := 0.0  ## degrees, [0,360)
	var end_heading := 0.0  ## degrees, [0,360)
	var turn_degrees := 0.0  ## the shortest turn between them, (-180,180]; +180 for the tie
	var duration := 1.0  ## seconds, over 0
	var phase := 0.0  ## [0,1]
	var entry_phase := 0.0  ## MARCH's when the turn leaves it, [0,1)
	var exit_phase := 0.0  ## and when it rejoins it

	func _init(p_start: float, p_end: float, p_turn: float, p_duration: float, p_phase: float, p_entry: float,
			p_exit: float) -> void:
		start_heading = p_start
		end_heading = p_end
		turn_degrees = p_turn
		duration = p_duration
		phase = p_phase
		entry_phase = p_entry
		exit_phase = p_exit

	## The same turn at `p_phase`.
	func at(p_phase: float) -> Operation:
		return Operation.new(start_heading, end_heading, turn_degrees, duration, p_phase, entry_phase, exit_phase)

	func finite() -> bool:
		return is_finite(start_heading) and is_finite(end_heading) and is_finite(turn_degrees) and is_finite(duration) \
			and is_finite(phase) and is_finite(entry_phase) and is_finite(exit_phase)


const _Math: GDScript = preload("res://scripts/map3d/map3d_cavalry_pivot_math.gd")
# Storage roundoff for a normalized float32 Vector3, not a contact tolerance.
const _UNIT_ROUNDOFF: float = 8.0 * 0.00000011920928955078125


## The phase-independent half of a turn, done once: validates the rest, the entry and exit poses, the
## operation and the contacts, for `sample_prepared`. The caller must not mutate any input afterwards.
static func prepare(rest: Map3DCavalryRig, entry: Dictionary, exit: Dictionary, operation: Operation,
		contacts: Dictionary[String, Map3DCavalryRig.Contact]) -> Prepared:
	if not _finite_rest(rest) or not _Math.all_finite(entry) or not _Math.all_finite(exit) \
			or not operation.finite() or not _finite_contacts(contacts):
		return Prepared.refused("nonfinite")
	if contacts.size() != Map3DCavalryRig.HOOVES.size() or not contacts.has_all(Map3DCavalryRig.HOOVES):
		return Prepared.refused("contacts_of_other_hooves")
	var reason: String = _validate_rest(rest)
	if reason != "":
		return Prepared.refused(reason)
	reason = operation_error(operation)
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
static func sample_prepared(prepared: Prepared, locals: Dictionary, operation: Operation) -> Map3DPivotPose:
	if not prepared.ok:
		return Map3DPivotPose.refused("unprepared")
	if not _Math.all_finite(locals) or not operation.finite():
		return Map3DPivotPose.refused("nonfinite")
	if operation.turn_degrees != prepared.turn_degrees:
		return Map3DPivotPose.refused("prepared_turn_mismatch")
	var reason: String = operation_error(operation)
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
static func _validate_contacts(rest: Map3DCavalryRig, entry_pose: Dictionary, exit_pose: Dictionary, turn_degrees: float,
		contacts: Dictionary[String, Map3DCavalryRig.Contact]) -> String:
	var entry: Dictionary = _Math.fk(rest.bones, entry_pose)
	var exit: Dictionary = _Math.fk(rest.bones, exit_pose)
	var turn_end: Transform3D = Transform3D(Basis(rest.turn_axis, deg_to_rad(turn_degrees)), Vector3.ZERO)
	for hoof: String in Map3DCavalryRig.HOOVES:
		var reason: String = _validate_contact(contacts[hoof])
		if reason != "":
			return hoof + ":" + reason
		var segments := contacts[hoof].segments
		if not _Math.is_close(segments[0].from, entry[hoof] * contacts[hoof].offset) or not _Math.is_close(segments[-1].to, turn_end * exit[hoof] * contacts[hoof].offset):
			return hoof + ":incompatible_native_endpoint"
	return ""


static func _solve_all(rest: Map3DCavalryRig, authored: Dictionary, operation: Operation, contacts: Dictionary[String, Map3DCavalryRig.Contact]) -> Map3DPivotPose:
	var locals: Dictionary = authored.duplicate(true)
	var globals: Dictionary = _Math.fk(rest.bones, locals)
	var turn: Transform3D = Transform3D(Basis(rest.turn_axis, deg_to_rad(operation.turn_degrees * operation.phase)), Vector3.ZERO)
	for hoof: String in Map3DCavalryRig.HOOVES:
		var contact := contacts[hoof]
		var curve: Map3DCavalryPivotMath.Placed = _Math.contact_at(contact, operation.phase, rest.turn_axis)
		if not curve.ok:
			return Map3DPivotPose.refused(hoof + ":" + curve.reason)
		var chain := Map3DCavalryRig.chain_of(hoof)
		var first := rest.bone(chain[0])
		var attachment: Vector3 = globals[first.name] * first.head
		var parent: String = first.parent
		var solved: Map3DPivotPose = _Math.solve_chain(rest, chain, locals, curve.value, globals[parent], turn, contact.offset)
		if not solved.ok:
			return Map3DPivotPose.refused(hoof + ":" + solved.reason)
		for name in chain:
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


static func _finite_rest(rest: Map3DCavalryRig) -> bool:
	return rest.turn_axis.is_finite() and rest.bones.all(func(bone: Map3DCavalryRig.Bone) -> bool:
		return bone.bind.is_finite() and bone.bind_global.is_finite() and bone.head.is_finite() and bone.tail.is_finite())


static func _finite_contacts(contacts: Dictionary[String, Map3DCavalryRig.Contact]) -> bool:
	for contact: Map3DCavalryRig.Contact in contacts.values():
		if not contact.offset.is_finite():
			return false
		for segment in contact.segments:
			if not is_finite(segment.start) or not is_finite(segment.end) or not segment.from.is_finite() \
					or not segment.to.is_finite() or not segment.from_derivative.is_finite() or not segment.to_derivative.is_finite():
				return false
	return true


static func _unit(value: Vector3) -> bool:
	return absf(value.length_squared() - 1.0) <= _UNIT_ROUNDOFF


static func _validate_rest(rest: Map3DCavalryRig) -> String:
	if not _unit(rest.turn_axis):
		return "turn_axis"
	var seen: Dictionary[String, Map3DCavalryRig.Bone] = {}
	var roots: int = 0
	for bone in rest.bones:
		if bone.name == "" or seen.has(bone.name) or not _Math.is_affine(bone.bind) or not _Math.is_affine(bone.bind_global) or bone.head == bone.tail:
			return "bone_data"
		if bone.parent == "":
			roots += 1
		elif not seen.has(bone.parent):
			return "hierarchy"
		seen[bone.name] = bone
	if roots != 1:
		return "hierarchy_root"
	var bind_globals: Dictionary = _Math.fk(rest.bones, rest.pose())
	for bone in rest.bones:
		var global: Transform3D = bind_globals[bone.name]
		if not _Math.all_finite(global) or not _Math.is_affine(global):
			return "bind_global_affine"
		if not _Math.is_close(global, bone.bind_global):
			return "bind_global_mismatch"
	for hoof: String in Map3DCavalryRig.HOOVES:
		var expected := Map3DCavalryRig.chain_of(hoof)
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


## Why `op` is no turn: a value out of its range, or not the shortest turn between its headings; ""
## when it is one.
static func operation_error(op: Operation) -> String:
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


static func _validate_pose(rest: Map3DCavalryRig, pose: Dictionary) -> String:
	if pose.size() != rest.bones.size():
		return "pose_schema"
	for bone in rest.bones:
		if not pose.has(bone.name) or not _Math.is_affine(pose[bone.name]):
			return "pose_affine"
	var globals: Dictionary = _Math.fk(rest.bones, pose)
	for global: Transform3D in globals.values():
		if not _Math.all_finite(global) or not _Math.is_affine(global):
			return "pose_global_affine"
	for hoof: String in Map3DCavalryRig.HOOVES:
		var chain := Map3DCavalryRig.chain_of(hoof)
		for i: int in range(1, chain.size()):
			var bone := rest.bone(chain[i])
			var parent := rest.bone(chain[i - 1])
			var head: Vector3 = globals[bone.name] * bone.head
			var tail: Vector3 = globals[parent.name] * parent.tail
			if not head.is_finite() or not tail.is_finite() or (pose[bone.name] * bone.head).distance_to(parent.tail) > _Math.EPS or head.distance_to(tail) > _Math.EPS:
				return "native_anatomical_connectivity"
	return ""


static func _validate_contact(contact: Map3DCavalryRig.Contact) -> String:
	if not _Math.is_affine(contact.offset) or contact.segments.is_empty():
		return "contact_data"
	var previous: Map3DCavalryRig.Segment
	for segment in contact.segments:
		if segment.start < 0.0 or segment.end > 1.0 or segment.start >= segment.end or not segment.mode in ["stance", "swing"] or not _Math.is_affine(segment.from) or not _Math.is_affine(segment.to):
			return "segment_data"
		if signf(segment.from.basis.determinant()) != signf(segment.to.basis.determinant()):
			return "affine_parity_change"
		if previous == null:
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
