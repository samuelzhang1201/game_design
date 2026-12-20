class_name Map3DRally
extends RefCounted
## A unit walks OUT of its battle, as Map3DBattleGroups walks it in: the ordinary piece that
## replaces its battle groups stands (or marches) at once, and each of its figures starts where a
## man of the battle stood and walks to his own place in it. He moves only the way he faces
## (he wheels as he goes, so he never slides), faster than his piece marches, so a unit that
## leaves the field gathers on the road. His player is held from the piece's (meta `duel`,
## Map3DUnitRig.play) until he is in his place. A unit drawn no more when its battle ends (beaten
## and gone out of sight) has no block to walk to: its men turn their backs on the foe, walk away
## and fade (`leave`); one with no man left falls. View-only; real seconds, no RNG.

const TREAD := 0.4  ## the least MARCH rate of a man wheeling on the spot: his feet step round


## Where the men of a battle piece stand as drawn, [{xz, yaw}].
static func starts_of(piece: Dictionary) -> Array:
	return (piece["groups"] as Array).map(func(group: Dictionary) -> Dictionary:
		var node: Node3D = group["piece"]["node"]
		return {"xz": Vector2(node.global_position.x, node.global_position.z), "yaw": node.global_rotation.y})


## `piece` (just built, not yet seated) is to be walked into from `starts`.
static func begin(piece: Dictionary, starts: Array) -> void:
	if starts.is_empty():
		return
	piece["rally"] = {"starts": starts}
	for anim: AnimationPlayer in piece["anims"]:
		Map3DClipChain.stop(anim)
		anim.set_meta("duel", true)


## The figures still on their way stood where they have got to, on the ground under them: after
## every seating or trail of the piece, which put them in their places. The first call pairs
## them with their starts (Map3DBattleWalk.lanes: no two ways cross).
static func lay(repo: DataRepository, piece: Dictionary, height_at: Callable) -> void:
	var rally: Dictionary = piece.get("rally", {})
	if rally.is_empty() or not piece.has("seat_key"):
		return
	if rally.has("starts"):
		var ahead := _forward(float(piece["seat_key"][1]))
		rally["men"] = Map3DBattleWalk.lanes(rally["starts"], range((piece["figs"] as Array).size()).map(
			func(i: int) -> Dictionary: return {"xz": _place_of(piece, i)}), Vector2(-ahead.y, ahead.x))
		rally.erase("starts")
	var node: Node3D = piece["node"]
	for i in (rally["men"] as Array).size():
		var man: Dictionary = rally["men"][i]
		var fig: Node3D = piece["figs"][i]
		if man.is_empty():
			continue
		var xz: Vector2 = man["xz"]
		fig.position = node.transform.affine_inverse() * Vector3(xz.x, node.position.y, xz.y)
		fig.rotation.y = float(man["yaw"]) - float(piece["seat_key"][1])
	Map3DUnitRig.plant(repo, height_at, piece)


## One frame of `code`'s men on their way; the last one in, the piece is an ordinary one.
static func step(repo: DataRepository, piece: Dictionary, code: String, delta: float, height_at: Callable) -> void:
	var rally: Dictionary = piece.get("rally", {})
	if not rally.has("men") or delta <= 0.0:
		return
	var k := (piece["node"] as Node3D).transform.basis.get_scale().x
	var clip_s := float(piece["clip_s"])
	var own := float(piece["stride_m"]) * k / clip_s if clip_s > 0.0 else 0.0
	var centre: Vector2 = piece["seat_key"][0]
	var marched := centre.distance_to(rally.get("centre", centre)) / delta
	rally["centre"] = centre
	var pace := maxf(own * repo.bal("map3d_rally_pace"), marched * repo.bal("map3d_rally_catch"))
	var turn := deg_to_rad(repo.bal("map3d_rally_turn_deg_per_s")) * delta
	for i in (rally["men"] as Array).size():
		var man: Dictionary = rally["men"][i]
		if man.is_empty():
			continue
		var to := _place_of(piece, i)
		var there := walk(man, to, float(piece["seat_key"][1]), pace * delta, turn)
		var anim: AnimationPlayer = piece["anims"][i]
		if there:
			rally["men"][i] = {}
			(piece["figs"][i] as Node3D).rotation.y = 0.0
			(piece["figs"][i] as Node3D).position = piece["slots"][i] + _trail(piece, i)
			Map3DDuelDriver.hand_back({"anim": anim, "piece": piece, "key": "%s:%d" % [code, i]},
				{"chain_lo": repo.bal("map3d_unit_chain_rest_min_s"), "chain_hi": repo.bal("map3d_unit_chain_rest_max_s"),
				"rows": repo.map3d_animation})
			piece["pace_key"] = []  # he takes the piece's own pace again (Map3DUnitRig.keep_pace)
			continue
		var closing := Map3DAnimator.row_of(repo.map3d_animation, Map3DSituations.RALLY_CLOSING)
		var march := Map3DAnimator.clip_named(anim, String(closing.get("action", "")))
		if march != "" and bool(piece.get("running", true)) and anim.current_animation != march:
			Map3DAnimator.play_from(anim, march, float(closing["blend_s"]), Map3DMarchLag.phase(code, i))
		var stature := (piece["figs"][i] as Node3D).scale.x
		anim.speed_scale = maxf(TREAD, float(man["moved"]) / delta / (own * stature)) if own > 0.0 else 1.0
	if (rally["men"] as Array).all(func(man: Dictionary) -> bool: return man.is_empty()):
		piece.erase("rally")
	lay(repo, piece, height_at)


## The men of `code`'s battle `piece`, about to be freed, leave the field on their own: handed to
## `layer` and added to `leaving` ({code, node, anim, clip, rate, speed, yaw, t}), or, the unit
## `dead`, to `duels` as bodies (Map3DDuelDriver.fall). They go straight away from the foe they faced,
## so where the unit marched to is not told.
static func leave(layer: Node3D, leaving: Array, piece: Dictionary, code: String, dead: bool, repo: DataRepository,
		duels: Map3DDuelDriver) -> void:
	var art: Dictionary = repo.army_art.get(String(piece.get("model", "")), {})
	var away := Map3DUnits.facing_yaw(-WarFront.facing_vector(int(piece.get("facing_deg", 0))))
	var hurry := repo.bal("map3d_leave_pace")
	for group: Dictionary in piece["groups"]:
		var child: Dictionary = group["piece"]
		(child["node"] as Node3D).reparent(layer)
		if dead:
			duels.fall(child, art, {"rows": repo.map3d_animation})
			continue
		child["walking"] = false  # a duel's step he was on is over
		var k := (child["node"] as Node3D).global_basis.get_scale().x
		_set_off(leaving, code, child["node"], child["anims"][0],
			String(Map3DAnimator.row_of(repo.map3d_animation, Map3DSituations.LEAVING_FIELD).get("action", "")), hurry,
			hurry * float(child["stride_m"]) * k / maxf(float(child["clip_s"]), 0.0001), away)
	var rider := Map3DCommanderRider.of_piece(piece)
	if rider != null and rider.visible:
		var man := rider.let_go(layer)
		_set_off(leaving, code, man["node"], man["anim"], man["clip"], 1.0, float(man["speed"]), away)


static func _set_off(leaving: Array, code: String, node: Node3D, anim: AnimationPlayer, clip: String,
		rate: float, speed: float, yaw: float) -> void:
	Map3DClipChain.stop(anim)
	anim.set_meta("duel", true)
	anim.set_meta("fallen", true)  # no duel claims, steps or releases him any more (Map3DDuelDriver._release)
	leaving.append({"code": code, "node": node, "anim": anim, "clip": Map3DAnimator.clip_named(anim, clip), "rate": rate,
		"speed": speed, "yaw": yaw, "t": 0.0})


## One frame of the men leaving: wheeling into their way as they go, they walk `map3d_leave_s`
## seconds, fade over `map3d_fall_fade_s` and are freed; at once when their unit is drawn again (`pieces`).
static func step_leaving(repo: DataRepository, leaving: Array, pieces: Dictionary, delta: float, height_at: Callable) -> void:
	for man: Dictionary in leaving.duplicate():
		var node: Node3D = man["node"]
		man["t"] = float(man["t"]) + delta
		var a := Map3DFall.alpha(float(man["t"]), repo.bal("map3d_leave_s"), repo.bal("map3d_fall_fade_s"))
		if a <= 0.0 or pieces.has(man["code"]):
			node.queue_free()
			leaving.erase(man)
			continue
		var anim: AnimationPlayer = man["anim"]
		if man["clip"] != "" and anim.current_animation != man["clip"]:
			Map3DAnimator.play(anim, man["clip"], float(Map3DAnimator.row_of(repo.map3d_animation, Map3DSituations.LEAVING_FIELD)["blend_s"]))
		var yaw := node.global_rotation.y
		var now := rotate_toward(yaw, float(man["yaw"]), deg_to_rad(repo.bal("map3d_rally_turn_deg_per_s")) * delta)
		node.global_rotate(Vector3.UP, now - yaw)
		var share := maxf(0.0, cos(angle_difference(now, float(man["yaw"]))))  # he sets off as he comes round
		anim.speed_scale = maxf(TREAD, float(man["rate"]) * share)
		var was := Vector2(node.global_position.x, node.global_position.z)
		var at := was + _forward(now) * float(man["speed"]) * share * delta
		node.global_position = Vector3(at.x, node.global_position.y + float(height_at.call(at)) - float(height_at.call(was)), at.y)
		Map3DCourierRide.apply(man, a)


## The bodies lying under `root`, about to be freed, are handed to `layer`: they fade in their own time.
static func keep_fallen(root: Node3D, layer: Node3D) -> void:
	for node: Node in root.get_children():
		var anim := Map3DUnits.find_anim(node)
		if anim != null and anim.has_meta("fallen"):
			node.reparent(layer)


## `man` ({xz, yaw}) one frame nearer `to`, at most `reach` metres and `turn` radians: he turns
## toward it and goes only the way he faces, less the further he still has to turn (`moved`, the
## ground he covered); on it he turns to `yaw`. Whether he stands there, facing it.
static func walk(man: Dictionary, to: Vector2, yaw: float, reach: float, turn: float) -> bool:
	var way := to - (man["xz"] as Vector2)
	man["moved"] = 0.0
	if man.get("there", false) or way.length() <= reach:
		man["there"] = true  # in his place: it may march on, and he with it
		man["moved"] = way.length()
		man["xz"] = to
		man["yaw"] = rotate_toward(float(man["yaw"]), yaw, turn)
		return absf(angle_difference(float(man["yaw"]), yaw)) < 0.001
	man["yaw"] = rotate_toward(float(man["yaw"]), Map3DUnits.facing_yaw(way), turn)
	var ahead := _forward(float(man["yaw"]))
	man["moved"] = minf(reach, maxf(0.0, way.dot(ahead))) * maxf(0.0, way.normalized().dot(ahead))
	man["xz"] = (man["xz"] as Vector2) + ahead * float(man["moved"])
	return false


static func _forward(yaw: float) -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


## How far figure `i` trails its slot on the march (Map3DUnitRig.lag).
static func _trail(piece: Dictionary, i: int) -> Vector3:
	return piece["lags"][i] if piece.has("lags") else Vector3.ZERO


## Figure `i`'s own place in the piece, world XZ.
static func _place_of(piece: Dictionary, i: int) -> Vector2:
	var at: Vector3 = (piece["node"] as Node3D).transform * (piece["slots"][i] + _trail(piece, i))
	return Vector2(at.x, at.z)
