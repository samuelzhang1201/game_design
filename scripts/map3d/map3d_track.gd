class_name Map3DTrack
extends RefCounted
## The way a drawn piece last advanced, in world XZ. It turns only once the piece stands MIN_M past
## where the way was last taken, so a halt, a stopped clock or a camera move never turns it.
## View-only.

const MIN_M := 0.5

var heading := Vector2.ZERO  ## unit length; ZERO while it has not moved
var trail := Vector2.ZERO  ## where the heading was last taken


func _init(at: Vector2) -> void:
	trail = at


## The piece is drawn at `at` now.
func advance(at: Vector2) -> void:
	if at.distance_to(trail) > MIN_M:
		heading = (at - trail).normalized()
		trail = at
