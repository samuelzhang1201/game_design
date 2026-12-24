class_name Map3DShadowCasters
extends RefCounted
## Which of a layer's things throw a shadow: each one while it is at least map3d_shadow_min_px
## high on the screen (Map3DCameraView.shadow_reach_m). A thing smaller than that lays a shadow
## of about a pixel, and it would still be drawn into every cascade of the sun's shadow it is in.
## The layer adds what may cast at all and steps this when the camera moves; without a camera
## everything added casts.

var __nodes: Array[GeometryInstance3D] = []
var __boxes: Array[AABB] = []  ## where each stands, in the world
var __tall: PackedFloat32Array = []  ## how high the highest of each stands, metres
var __eye := Vector3.INF  ## where the eye was when they were last looked through
var __reach := 0.0  ## a metre's reach then


func clear() -> void:
	__nodes.clear()
	__boxes.clear()
	__tall.clear()
	__eye = Vector3.INF


## The next step looks through them all: something else has set whether they cast.
func forget() -> void:
	__eye = Vector3.INF


## `node` stands in `box` (world) and its highest thing is `tall_m` high. It is judged at the next step.
func add(node: GeometryInstance3D, box: AABB, tall_m: float) -> void:
	__nodes.append(node)
	__boxes.append(box)
	__tall.append(tall_m)
	__eye = Vector3.INF


## Looks through them all once the eye has moved map3d_shadow_step_m, or the view's size changed.
func step(cam: Map3DCameraView) -> void:
	if cam.camera == null:
		return
	var eye := cam.camera.global_position
	var reach := cam.shadow_reach_m(1.0)
	if reach == __reach and eye.distance_to(__eye) < cam.repo.bal("map3d_shadow_step_m"):
		return
	__eye = eye
	__reach = reach
	for i in __nodes.size():
		var away := eye.distance_to(eye.clamp(__boxes[i].position, __boxes[i].end))
		__nodes[i].cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if away <= __tall[i] * reach \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
