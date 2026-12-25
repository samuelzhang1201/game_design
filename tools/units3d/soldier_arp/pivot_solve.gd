extends SceneTree
## Runs Map3DInfantryPivot.sample_transition on pivot_mapping.py's cases.
## Godot --headless --path . -s tools/units3d/soldier_arp/pivot_solve.gd -- INPUTS.json OUT.json
## OUT is pivot.py's sample package: {"cases": [{turn_udeg, failures, frames: [{phase, pose}]}]}.

const Pivot = preload("res://scripts/map3d/map3d_infantry_pivot.gd")


func _vector(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


func _basis(a: Array) -> Basis:
	return Basis(Vector3(a[0][0], a[1][0], a[2][0]), Vector3(a[0][1], a[1][1], a[2][1]), Vector3(a[0][2], a[1][2], a[2][2]))


func _transform(a: Array) -> Transform3D:
	return Transform3D(_basis(a), Vector3(a[0][3], a[1][3], a[2][3]))


func _array(t: Transform3D) -> Array:
	return [[t.basis.x.x, t.basis.y.x, t.basis.z.x, t.origin.x], [t.basis.x.y, t.basis.y.y, t.basis.z.y, t.origin.y],
		[t.basis.x.z, t.basis.y.z, t.basis.z.z, t.origin.z], [0.0, 0.0, 0.0, 1.0]]


func _pose(p: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for n: String in p:
		out[n] = _transform(p[n])
	return out


func _rest(raw: Dictionary) -> Pivot.Rest:
	var out := Pivot.Rest.new()
	for bone: Dictionary in raw.bones:
		out.bones.append(Pivot.Bone.new(bone.name, bone.parent, _transform(bone.local)))
	for row: Dictionary in raw.legs:
		var leg := Pivot.Leg.new()
		for n: String in ["hip", "knee", "ankle", "toe", "min_knee_rad", "max_knee_rad"]:
			leg.set(n, row[n])
		leg.pole = _vector(row.pole)
		leg.followers.assign(row.followers)
		out.legs.append(leg)
	return out


func _operation(raw: Dictionary) -> Pivot.Operation:
	var out := Pivot.Operation.new()
	out.duration_q = int(raw.duration_q)
	out.yaw0_udeg = int(raw.yaw0_udeg)
	out.turn_udeg = int(raw.turn_udeg)
	out.march_entry_phase = raw.march_entry_phase
	out.march_exit_phase = raw.march_exit_phase
	return out


func _goals(raw: Dictionary) -> Pivot.Goals:
	var out := Pivot.Goals.new()
	out.march_entry_phase = raw.march_entry_phase
	out.march_exit_phase = raw.march_exit_phase
	for hip: String in raw.legs:
		var c: Dictionary = raw.legs[hip]
		var foot := Pivot.Foot.new()
		foot.sole_bind = _transform(c.sole_bind)
		foot.toe_bind = _transform(c.toe_bind)
		for at: Dictionary in c.intervals:
			foot.intervals.append(Pivot.Interval.new(at.t0, at.t1, at.kind, _vector(at.point_from), _vector(at.point_to),
				_basis(at.sole_from), _basis(at.sole_to), _basis(at.toe_from), _basis(at.toe_to)))
		out.legs[hip] = foot
	return out


func _initialize() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var input: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(args[0]))
	var report: Dictionary = {"input_sha256": FileAccess.get_sha256(args[0]),
		"helper_sha256": FileAccess.get_sha256("res://scripts/map3d/map3d_infantry_pivot.gd"), "cases": []}
	for f: Dictionary in input.cases:
		var rest := _rest(f.rest)
		var op := _operation(f.op)
		var goals := _goals(f.contacts)
		var ends := Pivot.Ends.new(_pose(f.transition.entry_pose), _pose(f.transition.exit_pose))
		var row: Dictionary = {"turn_udeg": op.turn_udeg, "march_entry_phase": op.march_entry_phase,
			"march_exit_phase": op.march_exit_phase, "frames": [], "failures": []}
		for index: int in f.phases.size():
			var phase: float = f.phases[index]
			var result := Pivot.sample_transition(rest, _pose(f.reference_poses[index]), op.at(phase), goals, ends)
			if not result.ok:
				row.failures.append({"phase": phase, "reason": result.reason})
				continue
			var poses: Dictionary = {}
			for n: String in result.pose:
				poses[n] = _array(result.pose[n])
			row.frames.append({"phase": phase, "pose": poses})
		report.cases.append(row)
		print("PIVOT_SOLVE_CASE ", op.turn_udeg, " frames=", row.frames.size(), " failures=", row.failures.size())
	FileAccess.open(args[1], FileAccess.WRITE).store_string(JSON.stringify(report, "", true, true))
	quit()
