class_name Map3DLayerCouriers
extends Node3D
## The couriers on the 3D map: one small rider
## per courier of GameState.couriers, drawn RIDING the day the clock is running
## (CourierSystem.ride_ahead) at one pace over the whole day, reaching the column
## as the day ends, out of and home into the palace's door
## (Map3DCourierPalace). Map3DUnits sizes him: gallops while the clock runs, idles
## paused or not set out, a counter past the counter scale, and fades out where
## he delivered (Map3DCourierRide). Model: courier_art.csv. Never the session.


## His square counter past the counter scale, and its click box, design px
## (edited on the node).
@export var counter_px := 16.0
## The real seconds he takes to fade out once he delivers — as the
## day ends, when the kernel lets him go.
@export var fade_s := 0.6
## How far outside the palace's walls he waits and rides out (Map3DCourierPalace.door), metres.
@export var palace_gap_m := 20.0


## A courier's drawn piece.
class Courier extends Map3DCourierRide.Fading:
	var height_m := 0.01  ## the model's, its own metres
	var half_w_m := 0.0
	var extent := Vector2.ZERO  ## its rest half extents on the ground
	var size := 1.0  ## courier_art.csv's
	var stride_m := 0.0
	var clip_s := 1.0  ## its gallop's length
	var action := ""  ## the action it plays; "" before its first


var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
var _pieces: Dictionary[int, Courier] = {}
var _shown_xz: Dictionary = {}
var _rects: Dictionary = {}
var _scenes: Dictionary = {}
## id -> {key, from, ahead, rest, length, share}: today's ride, remade when the kernel moves him or the day turns.
var _rides: Dictionary = {}
## id -> the road still ahead of the drawn rider, in world XZ.
var _left: Dictionary = {}
## id -> the day's share when a courier not yet ridden was first seen (sent mid-day).
var _start: Dictionary = {}
var _ghosts: Dictionary = {}  # id -> real seconds fading where he delivered (Map3DCourierRide.ghost)


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView) -> void:
	ctx = p_ctx
	cam = p_cam
	game = p_game
	if not cam.camera_moved.is_connected(refresh):
		cam.camera_moved.connect(refresh)
	refresh()


## id -> where he is drawn, world XZ.
func shown_positions() -> Dictionary:
	return _shown_xz


## id -> where he is drawn on screen (Map3DCourierBox).
func screen_rects() -> Dictionary:
	return _rects


## Nothing is placed while the map is out of the tree (a loaded map handed to a new screen is sized
## as it enters, before its camera has): activate() places the camera again.
func refresh() -> void:
	if ctx == null or cam.camera == null or not cam.camera.is_inside_tree():
		return
	_rects = {}
	var live: Dictionary = {}
	for c: Dictionary in game.couriers():
		var id := int(c["id"])
		live[id] = true
		if not _shown_xz.has(id):
			_shown_xz[id] = _drawn_xz(c)
		_place(c, _shown_xz[id])
	for id in _pieces.keys():
		if not live.has(id) and not _ghost(id):
			_pieces[id].node.queue_free()
			_pieces.erase(id)
	for id in _shown_xz.keys():
		if not live.has(id):
			_shown_xz.erase(id)
			_rides.erase(id)
			_left.erase(id)
			_start.erase(id)


func _ghost(id: int) -> bool:  # Map3DCourierRide.ghost, his fade carried on
	return Map3DCourierRide.ghost(_ghosts, id, _rides.get(id, {}), _pieces[id], 0.0)


## Draw each rider where the day's share has him on today's ride; true when
## anything changed (the HUD redraws). Also syncs his gallop/idle and its pace.
func step(delta: float) -> bool:
	if ctx == null or cam.camera == null:
		return false
	Map3DCourierRide.fade_ghosts(_ghosts, _pieces, delta, fade_s)
	var list := game.couriers()
	var dirty := list.size() != _shown_xz.size()
	for c: Dictionary in list:
		var id := int(c["id"])
		var xz := _drawn_xz(c)
		var moving: bool = _shown_xz.has(id) and _shown_xz[id] != xz
		var prev: Vector2 = _shown_xz.get(id, xz)
		if _pieces.has(id):
			var piece := _pieces[id]
			var k := piece.node.transform.basis.get_scale().x
			var pace := Map3DUnitRig.march_rate(ctx.repo, prev.distance_to(xz) / maxf(delta, 0.001), k,
				piece.clip_s, piece.stride_m)
			_sync(piece, Map3DSituations.courier(moving or not _waiting(c, xz), game.clock_speed() > 0.0), pace)
		if not _shown_xz.has(id) or _shown_xz[id] != xz:
			_shown_xz[id] = xz
			dirty = true
	if dirty:
		refresh()
	return dirty


## Where he is drawn now, remembering the road still ahead of that spot.
func _drawn_xz(c: Dictionary) -> Vector2:
	var ride := _ride_of(c)
	var queue: Array = (ride["ahead"] as Array).duplicate()
	var done := minf(_share_of(c) / maxf(float(ride["share"]), 0.001), 1.0)  # he rides at his own pace
	var at := Map3DCourierRide.walk_along(ride["from"], queue, float(ride["length"]) * done)
	queue.append_array(ride["rest"])
	_left[int(c["id"])] = queue
	return at


## How much of today's ride he has done: the day's share, or — sent today — since then.
func _share_of(c: Dictionary) -> float:
	var id := int(c["id"])
	var share := game.day_share()
	if int(c.get("days", 0)) > 0:
		_start.erase(id)
		return share
	if not _start.has(id):
		_start[id] = share
	var s0 := float(_start[id])
	return clampf((share - s0) / (1.0 - s0), 0.0, 1.0) if s0 < 1.0 else 0.0


func _ride_of(c: Dictionary) -> Dictionary:
	var id := int(c["id"])
	var st := game.state()
	var path: Array = c["path"]
	var key := [int(c["x_m"]), int(c["y_m"]), path.size(), int(c.get("aim_x_m", 0)),
		int(c.get("aim_y_m", 0)), st.absolute_day() if st != null else 0]
	if _rides.has(id) and (game.settling() or _rides[id]["key"] == key):
		return _rides[id]
	var day: Dictionary = CourierSystem.ride_ahead(ctx.repo, st, c) if st != null else {"points": [], "share": 1.0, "ends": false}
	var passed: Array = day["points"]
	var ahead: Array = []
	for m: Vector2i in passed:
		ahead.append(_world_of_m(m))
	var rest: Array = []
	for i in range(maxi(passed.size() - 1, 0), path.size()):
		rest.append(_world_of_m(Vector2i(int(path[i][0]), int(path[i][1]))))
	# he sets out from, and rides home into, the palace's door (Map3DCourierPalace)
	var road := Map3DCourierPalace.dress_physical(ctx.repo, ctx.houses(), _target_xz(c),
		ahead, rest, palace_gap_m, ctx.to_world, int(c.get("days", 0)) == 0)
	var ride := {"key": key, "from": road["from"], "ahead": road["ahead"], "rest": road["rest"], "share": float(day["share"]),
		"length": Map3DCourierRide.length_along(road["from"], road["ahead"]), "ends": bool(day["ends"])}
	_rides[id] = ride
	return ride


func _world_of_m(m: Vector2i) -> Vector2:
	return ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, m))


func _target_xz(c: Dictionary) -> Vector2:  # where the kernel has him
	return _world_of_m(Vector2i(int(c["x_m"]), int(c["y_m"])))


## He faces the next point of the road ahead of where he is drawn.
func _heading_from(id: int, xz: Vector2, c: Dictionary) -> Vector2:
	for p: Vector2 in _left.get(id, []):
		if p.distance_to(xz) > 0.01:
			return (p - xz).normalized()
	return _heading(c)


func _heading(c: Dictionary) -> Vector2:  # the next waypoint of his road
	var path: Array = c["path"]
	var d := Vector2.ZERO if path.is_empty() else Vector2(float(path[0][0]) - float(c["x_m"]), float(path[0][1]) - float(c["y_m"]))
	return d.normalized() if d.length() > 0.5 else Vector2.ZERO


func _place(c: Dictionary, xz: Vector2) -> void:
	var id := int(c["id"])
	var repo := ctx.repo
	var s_px := cam.viewport_px_scale()
	var centre := Vector3(xz.x, ctx.height_at(xz), xz.y)
	if cam.camera.is_position_behind(centre):
		if _pieces.has(id):
			_pieces[id].node.visible = false
		return
	var counter := Map3DUnits.as_counters(repo, ctx.meta, cam.distance, cam.view_size.y)
	var piece: Courier = null if counter else _piece_of(c)
	if piece == null:
		if _pieces.has(id):
			_pieces[id].node.visible = false
		var at: Vector2 = cam.camera.unproject_position(centre) / s_px
		var half := counter_px * 0.5
		_rects[id] = _box_of(Rect2(at - Vector2(half, half), Vector2(half, half) * 2.0), true, id, xz, c)
		return
	var node := piece.node
	node.visible = true
	var ref_m := Map3DGeometry.distance_for_bar(repo, ctx.meta, repo.bal("map3d_zoom_start_scale"), cam.view_size.y)
	var k := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), cam.view_size.y, ref_m,
		piece.height_m, piece.size * repo.bal("map3d_piece_size"))
	var eye := Vector2(cam.camera.global_position.x, cam.camera.global_position.z)
	var heading := _heading_from(id, xz, c)
	var yaw := Map3DUnits.yaw_for(heading, eye, xz)
	var sit := Map3DUnits.seat_at(repo, ctx.height_at, xz, piece.extent, yaw, k)
	var high := piece.height_m * k
	var ground := Vector3(xz.x, float(sit["y"]) + high * repo.bal("map3d_unit_seat_clear")
		- repo.bal("map3d_unit_sink_m"), xz.y)
	var up: Vector3 = sit["normal"]
	node.transform = Transform3D((Basis(Quaternion(Vector3.UP, up)) * Basis(Vector3.UP, yaw))
		.scaled(Vector3(k, k, k)), ground)
	_rects[id] = _box_of(Map3DUnits.screen_box(cam.camera, ground, high, piece.half_w_m * k, s_px),
		false, id, xz, c)


func _box_of(rect: Rect2, counter: bool, id: int, xz: Vector2, c: Dictionary) -> Map3DCourierBox:
	var box := Map3DCourierBox.new()
	box.rect = rect
	box.counter = counter
	box.lead = _lead(id, xz)
	box.waiting = _waiting(c, xz)
	return box


func _waiting(c: Dictionary, xz: Vector2) -> bool:  # not yet set out: where his drawn ride starts
	return int(c["days"]) == 0 and xz.distance_to((_rides.get(int(c["id"]), {}) as Dictionary).get("from", _target_xz(c))) < 0.5


func _lead(id: int, xz: Vector2) -> Array:
	var out: Array = [xz]
	out.append_array(_left.get(id, []))
	return out


## Put his AnimationPlayer into his `situation`'s clip (map3d_animation.csv), blended;
## a pace for the gallop.
func _sync(piece: Courier, situation: String, pace: float) -> void:
	var anim := piece.anim
	if anim == null:
		return
	var row := Map3DAnimator.row_of(ctx.repo.map3d_animation, situation)
	var action := String(row.get("action", ""))
	var clip := Map3DAnimator.clip_named(anim, action)
	if clip == "":
		return
	if piece.action != action:
		Map3DAnimator.play(anim, clip, float(row["blend_s"]))
		piece.action = action
	anim.speed_scale = pace if situation == Map3DSituations.COURIER_GALLOPING else 1.0


## The courier's piece, made on first sight; null for a kind with no model.
func _piece_of(c: Dictionary) -> Courier:
	var id := int(c["id"])
	if _pieces.has(id):
		return _pieces[id]
	var art: Dictionary = ctx.repo.courier_art.get(String(c["kind"]), {})
	var path := GameArt.path(GameArt.COURIER_MODELS, String(c["kind"]))
	var scene := _scene(path) if path != "" else null
	if scene == null:
		return null
	var node := scene.instantiate() as Node3D
	node.name = "Courier%d" % id
	add_child(node)  # no owner: never saved into the authored scene
	Map3DFigureFront.apply(node)  # drawn over houses and woods
	var span := Map3DUnits.model_size(node)
	var anims := Map3DUnits.find_anim(node)
	var gallop := Map3DAnimator.clip_named(anims, String(Map3DAnimator.row_of(ctx.repo.map3d_animation,
		Map3DSituations.COURIER_GALLOPING).get("action", ""))) if anims != null else ""
	var piece := Courier.new(node, anims)
	piece.height_m = maxf(span.y, 0.01)
	piece.half_w_m = span.x  # already a half width: model_size measures from the node's own origin
	piece.extent = Map3DUnits.stand_extent(node)
	piece.size = float(art.get("size", "1"))
	piece.stride_m = float(art.get("stride_m", "0"))
	if gallop != "":
		piece.clip_s = anims.get_animation(gallop).length
	_pieces[id] = piece
	return piece


func _scene(path: String) -> PackedScene:
	if _scenes.has(path):
		return _scenes[path]
	var scene := Map3DAssetCache.scene(path)  # loaded once, kept between views
	if scene == null:
		Map3DWorldLoader.warn_once("couriers:" + path, "map3d couriers: no model at " + path)
	_scenes[path] = scene
	return scene
