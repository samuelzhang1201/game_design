class_name Map3DCavalryRig
extends RefCounted
## A mounted model at rest, for Map3DCavalryPivot: the axis it turns about and its bones, parents
## first, one of them the root. Its hoof chains are the same on every model (chain_of).

const HOOVES: Array[String] = ["FrontHoof.L", "FrontHoof.R", "HindHoof.L", "HindHoof.R"]

var turn_axis := Vector3.UP  ## a unit vector
var bones: Array[Bone] = []


class Bone:
	var name := ""
	var parent := ""  ## "" for the root
	var bind := Transform3D.IDENTITY  ## its local at rest
	## The independently retained full inverse-bind reference: FK of `bind` must match it, including
	## twist and shear. Never made anew from a pose.
	var bind_global := Transform3D.IDENTITY
	var head := Vector3.ZERO
	var tail := Vector3.ZERO

	func _init(p_name: String, p_parent: String, p_bind: Transform3D, p_bind_global: Transform3D,
			p_head: Vector3, p_tail: Vector3) -> void:
		name = p_name
		parent = p_parent
		bind = p_bind
		bind_global = p_bind_global
		head = p_head
		tail = p_tail


## A hoof's contact through the turn: the sole's frame on the hoof, and its segments, which partition
## [0,1] in order.
class Contact:
	var offset := Transform3D.IDENTITY
	var segments: Array[Segment] = []

	func _init(p_offset: Transform3D, p_segments: Array[Segment]) -> void:
		offset = p_offset
		segments = p_segments


## The sole from phase `start` to `end`, in the turn's fixed START ground frame: "stance" (constant)
## or "swing". The derivatives are by phase.
class Segment:
	var start := 0.0
	var end := 0.0
	var mode := ""
	var from := Transform3D.IDENTITY
	var to := Transform3D.IDENTITY
	var from_derivative := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)
	var to_derivative := Transform3D(Basis(Vector3.ZERO, Vector3.ZERO, Vector3.ZERO), Vector3.ZERO)

	func _init(p_start: float, p_end: float, p_mode: String, p_from: Transform3D, p_to: Transform3D) -> void:
		start = p_start
		end = p_end
		mode = p_mode
		from = p_from
		to = p_to


## The bones a hoof's contact turns, the first below the body and the hoof last.
static func chain_of(hoof: String) -> Array[String]:
	var side := hoof.right(2)
	if hoof.begins_with("Front"):
		return ["FrontScapula" + side, "FrontUpperArm" + side, "FrontForearm" + side, "FrontCannon" + side, "FrontHoof" + side]
	return ["HindThigh" + side, "HindShin" + side, "HindCannon" + side, "HindHoof" + side]


## The bone called `name`; null when there is none.
func bone(name: String) -> Bone:
	for each in bones:
		if each.name == name:
			return each
	return null


## Bone name -> its local at rest.
func pose() -> Dictionary:
	var out := {}
	for each in bones:
		out[each.name] = each.bind
	return out
