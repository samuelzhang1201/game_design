class_name Map3DFooting
extends RefCounted
## How a piece sits on the ground its footprint sampled (Map3DUnits.seat). View-only.

var y := 0.0  ## the height of the piece's centre
var up := Vector3.UP  ## the ground's own up, its slope held to the most a piece tilts


func _init(p_y := 0.0, p_up := Vector3.UP) -> void:
	y = p_y
	up = p_up
