class_name WarRoomBoard
extends RefCounted
## The easel's board in the war room: the panel the missive board is drawn on,
## the camera's fly from the table to stand square before it and back, and the
## clicks and drags the board takes while it holds the camera. WarRoomView makes
## one (`board`) over its BoardPanel node.

## The view that holds the board (its camera, its state, its signals).
var host: WarRoomView
var panel: MeshInstance3D
var mode := "table"      # table, to_board, board, to_table
var fly_t := 0.0
var fly_from := Transform3D()
var table_pose := Transform3D()
var dist := 1.0
var offset := Vector2.ZERO
var dragged := false
var press := Vector2.ZERO


func _init(view: WarRoomView, board_panel: MeshInstance3D) -> void:
	host = view
	panel = board_panel


## The easel's panel shows `tex` (the board-only MissiveScreen's viewport).
func set_texture(tex: Texture2D) -> void:
	var mat := (panel.material_override as StandardMaterial3D).duplicate() as StandardMaterial3D
	mat.albedo_texture = tex
	panel.material_override = mat


## True when any of the panel (its centre or a corner) is in view, or the
## camera is the board's (the screen renders the board's viewport only then:
## a board half in view must not show black).
func visible() -> bool:
	if mode != "table":
		return true
	var half := __size() * 0.5
	var view := Rect2(Vector2.ZERO, host.size)
	for c: Vector2 in [Vector2.ZERO, Vector2(-half.x, -half.y), Vector2(half.x, -half.y), Vector2(-half.x, half.y), half]:
		var p := panel.global_transform * Vector3(c.x, c.y, 0.0)
		if not host.camera().is_position_behind(p) and view.has_point(host.camera().unproject_position(p) / host.window_scale()):
			return true
	return false


func __size() -> Vector2:
	return (panel.mesh as QuadMesh).size


func __pose() -> Transform3D:
	return WarBoard.pose(panel.global_transform, dist, offset)


## Fly the camera to the easel's board (spec §1.3); the table's pose is kept
## for the flight back.
func enter() -> void:
	if mode != "table":
		return
	# the HUD's marks are screen px of the TABLE's view: none of them (the
	# selection's rings, the pennants' dashes, the pencils) hangs over the
	# board while the camera is away
	(host.get_node("%Hud") as CanvasItem).visible = false
	(host.get_node("%PlanHud") as CanvasItem).visible = false   # the drafts' pencils and the live strokes too
	table_pose = host.camera().transform
	fly_from = table_pose
	dist = host.st.repo.bal("war_board_distance_m")
	offset = Vector2.ZERO
	fly_t = 0.0
	mode = "to_board"
	host.board_entered.emit()


func leave() -> void:
	if mode != "board" and mode != "to_board":
		return
	fly_from = host.camera().transform
	fly_t = 0.0
	mode = "to_table"


## One frame of a flight; true while the camera belongs to the board.
func step(delta: float) -> bool:
	if mode == "to_board" or mode == "to_table":
		fly_t += delta / maxf(host.st.repo.bal("war_board_fly_s"), 0.01)
		var to := __pose() if mode == "to_board" else table_pose
		host.camera().transform = WarBoard.fly(fly_from, to, fly_t)
		if fly_t >= 1.0:
			if mode == "to_table":
				mode = "table"
				(host.get_node("%Hud") as CanvasItem).visible = true
				(host.get_node("%PlanHud") as CanvasItem).visible = true
				host.apply_camera()   # the marks redrawn where the table's view puts them
				host.board_left.emit()
				return false
			mode = "board"
		return true
	return mode == "board"


func uv(screen_px: Vector2) -> Vector2:
	var s := screen_px * host.window_scale()
	return WarBoard.uv_of(panel.global_transform, __size(), host.camera().project_ray_origin(s), host.camera().project_ray_normal(s))


## Input while the board holds the camera: a left click (not a drag) on the
## panel is the board's, the wheel leans, a left drag pans in its plane.
func input(event: InputEvent) -> void:
	host.accept_event()
	if mode != "board":
		return
	var mb := event as InputEventMouseButton
	var mm := event as InputEventMouseMotion
	if mb != null and mb.pressed and mb.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
		var step := host.st.repo.bal("war_cam_zoom_step")
		dist = clampf(dist * (1.0 / step if mb.button_index == MOUSE_BUTTON_WHEEL_UP else step),
			host.st.repo.bal("war_board_min_m"), host.st.repo.bal("war_board_max_m"))
		host.camera().transform = __pose()
	elif mm != null and (mm.button_mask & MOUSE_BUTTON_MASK_LEFT):
		if mm.position.distance_to(press) > host.st.repo.bal("war_click_slop_px"):
			dragged = true   # past the slop a press is a pan, not a click
		if dragged:
			offset = WarBoard.clamp_offset(offset + Vector2(-mm.relative.x, mm.relative.y)
				* dist * host.st.repo.bal("war_pan_drag_speed"), __size())
			host.camera().transform = __pose()
	elif mm != null:
		var uv := uv(mm.position)
		if uv.x >= 0.0:
			host.board_hovered.emit(uv)
	elif mb != null and mb.button_index == MOUSE_BUTTON_LEFT:
		var uv := uv(mb.position)
		if mb.pressed:
			dragged = false
			press = mb.position
			if uv.x >= 0.0:
				host.board_clicked.emit(uv, mb)
		else:
			# the release always reaches the board, so its button is never left
			# held; a pan's lands off the board, where no note fires (review I1)
			host.board_clicked.emit(Vector2(-1, -1) if dragged else uv, mb)
