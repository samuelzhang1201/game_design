class_name Map3DRally
extends RefCounted
## A unit walks OUT of its battle, as Map3DBattleGroups walks it in: the ordinary piece that
## replaces its battle groups stands (or marches) at once, and each of its figures starts where a
## man of the battle stood and walks to his own place in it. He moves only the way he faces
## (he wheels as he goes, so he never slides), faster than his piece marches, so a unit that
## leaves the field gathers on the road. A piece of a single figure starts from the man nearest the
## middle, and every figure grows from the size he fought at to his piece's. His player is held from the piece's (meta `duel`,
## Map3DAnimator.act) until he is in his place. A unit drawn no more when its battle ends (beaten
## and gone out of sight) has no block to walk to: its men turn their backs on the foe, walk away
## and fade (`leave`); one with no man left falls. View-only; real seconds, no RNG.

const TREAD := 0.4  ## the least MARCH rate of a man wheeling on the spot: his feet step round


## A man of a unit drawn no more, walking off the battlefield.
class Leaver extends Map3DCourierRide.Fading:
	var code := ""  ## his unit
	var clip := ""  ## the clip he walks with; "" none
	var rate := 1.0  ## how fast it plays
	var speed := 0.0  ## world metres a second
	var yaw := 0.0  ## the way he goes
	var t := 0.0  ## seconds since he set off


## Where the men of a battle piece stand as drawn.
static func starts_of(piece: Map3DPiece) -> Array[Map3DPiece.Stand]:
	var starts: Array[Map3DPiece.Stand] = []
	for group: Map3DPiece.Group in piece.battle.groups:
		starts.append(Map3DPiece.Stand.of(group.figure.build.node))
	return starts


## `piece` (just built, not yet seated) is to be walked into from `starts`.
static func begin(piece: Map3DPiece, starts: Array[Map3DPiece.Stand]) -> void:
	if starts.is_empty():
		return
	piece.rally = Map3DPiece.Rally.new()
	piece.rally.starts = starts
	if piece.build.figs.size() == 1:
		var middle := Vector2.ZERO
		for start in starts:
			middle += start.xz / starts.size()
		var nearest := starts[0]
		for start in starts:
			if start.xz.distance_to(middle) < nearest.xz.distance_to(middle):
				nearest = start
		piece.rally.starts = [nearest]
	for fig: Node3D in piece.build.figs:
		piece.rally.sizes.append(fig.scale)
	for anim: AnimationPlayer in piece.build.anims:
		Map3DClipChain.stop(anim)
		anim.set_meta("duel", true)


## The figures still on their way stood where they have got to, on the ground under them: after
## every seating or trail of the piece, which put them in their places. The first call pairs
## them with their starts (Map3DBattleWalk.lanes: no two ways cross).
static func lay(repo: DataRepository, piece: Map3DPiece, height_at: Callable) -> void:
	var rally := piece.rally
	if rally == null or piece.seat.key.is_empty():
		return
	var seat_yaw := float(piece.seat.key[1])
	if not rally.starts.is_empty():
		var ahead := _forward(seat_yaw)
		var places := PackedVector2Array(range(piece.build.figs.size()).map(func(i: int) -> Vector2: return _place_of(piece, i)))
		for start: Map3DPiece.Stand in Map3DBattleWalk.lanes(rally.starts, places, Vector2(-ahead.y, ahead.x)):
			rally.men.append(Map3DPiece.RallyMan.new(start.xz, start.yaw))
		rally.starts = []
	var node := piece.build.node
	for i in rally.men.size():
		var man := rally.men[i]
		var fig: Node3D = piece.build.figs[i]
		if man == null:
			continue
		fig.position = node.transform.affine_inverse() * Vector3(man.xz.x, node.position.y, man.xz.y)
		fig.rotation.y = man.yaw - seat_yaw
		fig.scale = rally.sizes[i] * lerpf(1.0 / repo.bal("map3d_piece_size"), 1.0, rally.grown)
	Map3DUnitRig.plant(repo, height_at, piece)


## One frame of `code`'s men on their way; the last one in, the piece is an ordinary one.
static func step(repo: DataRepository, piece: Map3DPiece, code: String, delta: float, height_at: Callable) -> void:
	var rally := piece.rally
	if rally == null or rally.men.is_empty() or delta <= 0.0:
		return
	var k := piece.build.node.transform.basis.get_scale().x
	var clip_s := piece.build.clip_s
	var own := piece.build.stride_m * k / clip_s if clip_s > 0.0 else 0.0
	var centre: Vector2 = piece.seat.key[0]
	var marched := centre.distance_to(rally.centre if rally.has_centre else centre) / delta
	rally.centre = centre
	rally.has_centre = true
	rally.grown = minf(1.0, rally.grown + delta / repo.bal("map3d_rally_grow_s"))
	var pace := maxf(own * repo.bal("map3d_rally_pace"), marched * repo.bal("map3d_rally_catch"))
	var turn := deg_to_rad(repo.bal("map3d_rally_turn_deg_per_s")) * delta
	for i in rally.men.size():
		var man := rally.men[i]
		if man == null:
			continue
		var to := _place_of(piece, i)
		var there := walk(man, to, float(piece.seat.key[1]), pace * delta, turn)
		var anim: AnimationPlayer = piece.build.anims[i]
		var fig: Node3D = piece.build.figs[i]
		if there and rally.grown >= 1.0:
			rally.men[i] = null
			fig.rotation.y = 0.0
			fig.scale = rally.sizes[i]
			fig.position = piece.build.slots[i] + _trail(piece, i)
			Map3DDuelPace.hand_back(anim, piece, "%s:%d" % [code, i],
				{"chain_lo": repo.bal("map3d_unit_chain_rest_min_s"), "chain_hi": repo.bal("map3d_unit_chain_rest_max_s"),
				"rows": repo.map3d_animation})
			Map3DUnitRig.drop_pace(piece)  # he takes the piece's own pace again (Map3DUnitRig.keep_pace)
			continue
		var closing := Map3DAnimator.row_of(repo.map3d_animation, Map3DSituations.RALLY_CLOSING)
		var march := Map3DAnimator.clip_named(anim, String(closing.get("action", "")))
		if march != "" and piece.lag.running and anim.current_animation != march:
			Map3DAnimator.play_from(anim, march, float(closing["blend_s"]), Map3DMarchLag.phase(code, i))
		var stature := fig.scale.x
		anim.speed_scale = maxf(TREAD, man.moved / delta / (own * stature)) if own > 0.0 else 1.0
	if rally.men.all(func(man: Map3DPiece.RallyMan) -> bool: return man == null):
		piece.rally = null
	lay(repo, piece, height_at)


## The men of `code`'s battle `piece`, about to be freed, leave the field on their own: handed to
## `layer` and added to `leaving`, or, the unit `dead`, to `duels` as bodies (Map3DDuelDriver.lose).
## They go straight away from the foe they faced, so where the unit marched to is not told.
static func leave(layer: Node3D, leaving: Array[Leaver], piece: Map3DPiece, code: String, dead: bool, repo: DataRepository,
		duels: Map3DDuelDriver) -> void:
	var art: Dictionary = repo.army_art.get(piece.build.model, {})
	var away := Map3DUnits.facing_yaw(-WarFront.facing_vector(piece.battle.facing_deg))
	var hurry := repo.bal("map3d_leave_pace")
	var action := String(Map3DAnimator.row_of(repo.map3d_animation, Map3DSituations.LEAVING_FIELD).get("action", ""))
	var fallen: Array[Map3DPiece] = []
	for group: Map3DPiece.Group in piece.battle.groups:
		var child := group.figure
		var node := child.build.node
		node.reparent(layer)
		if dead:
			fallen.append(child)
			continue
		Map3DBattleGroups.halt(child)  # the walk he was on is over
		var man := Leaver.new(node, child.build.anims[0])
		man.clip = Map3DAnimator.clip_named(man.anim, action)
		man.rate = hurry
		man.speed = hurry * child.build.stride_m * node.global_basis.get_scale().x / maxf(child.build.clip_s, 0.0001)
		_set_off(leaving, man, code, away)
	duels.lose(fallen, art, Map3DDuelDriver.tune_of(repo), piece.battle.id)
	var rider := Map3DCommanderRider.of_piece(piece)
	if rider != null and rider.visible:
		_set_off(leaving, rider.let_go(layer), code, away)


static func _set_off(leaving: Array[Leaver], man: Leaver, code: String, yaw: float) -> void:
	Map3DClipChain.stop(man.anim)
	man.anim.set_meta("duel", true)
	man.anim.set_meta("fallen", true)  # no duel claims, steps or releases him any more (Map3DDuelPace.release)
	man.code = code
	man.yaw = yaw
	leaving.append(man)


## One frame of the men leaving: wheeling into their way as they go, they walk `map3d_leave_s`
## seconds, fade over `map3d_fall_fade_s` and are freed; at once when their unit is drawn again (`pieces`).
static func step_leaving(repo: DataRepository, leaving: Array[Leaver], pieces: Dictionary, delta: float, height_at: Callable) -> void:
	for man: Leaver in leaving.duplicate():
		var node := man.node
		man.t += delta
		var a := Map3DFall.alpha(man.t, repo.bal("map3d_leave_s"), repo.bal("map3d_fall_fade_s"))
		if a <= 0.0 or pieces.has(man.code):
			node.queue_free()
			leaving.erase(man)
			continue
		var anim := man.anim
		if man.clip != "" and anim.current_animation != man.clip:
			Map3DAnimator.play(anim, man.clip, float(Map3DAnimator.row_of(repo.map3d_animation, Map3DSituations.LEAVING_FIELD)["blend_s"]))
		var yaw := node.global_rotation.y
		var now := rotate_toward(yaw, man.yaw, deg_to_rad(repo.bal("map3d_rally_turn_deg_per_s")) * delta)
		node.global_rotate(Vector3.UP, now - yaw)
		var share := maxf(0.0, cos(angle_difference(now, man.yaw)))  # he sets off as he comes round
		anim.speed_scale = maxf(TREAD, man.rate * share)
		var was := Vector2(node.global_position.x, node.global_position.z)
		var at := was + _forward(now) * man.speed * share * delta
		node.global_position = Vector3(at.x, node.global_position.y + float(height_at.call(at)) - float(height_at.call(was)), at.y)
		Map3DCourierRide.apply(man, a)


## The bodies lying under `root`, about to be freed, are handed to `layer`: they lie there until their battle is over.
static func keep_fallen(root: Node3D, layer: Node3D) -> void:
	for node: Node in root.get_children():
		var anim := Map3DUnits.find_anim(node)
		if anim != null and anim.has_meta("fallen"):
			node.reparent(layer)


## `man` one frame nearer `to`, at most `reach` metres and `turn` radians: he turns
## toward it and goes only the way he faces, less the further he still has to turn (`moved`, the
## ground he covered); on it he turns to `yaw`. Whether he stands there, facing it.
static func walk(man: Map3DPiece.RallyMan, to: Vector2, yaw: float, reach: float, turn: float) -> bool:
	var way := to - man.xz
	if man.there or way.length() <= reach:
		man.there = true  # in his place: it may march on, and he with it
		man.moved = way.length()
		man.xz = to
		man.yaw = rotate_toward(man.yaw, yaw, turn)
		return absf(angle_difference(man.yaw, yaw)) < 0.001
	man.yaw = rotate_toward(man.yaw, Map3DUnits.facing_yaw(way), turn)
	var ahead := _forward(man.yaw)
	man.moved = minf(reach, maxf(0.0, way.dot(ahead))) * maxf(0.0, way.normalized().dot(ahead))
	man.xz += ahead * man.moved
	return false


static func _forward(yaw: float) -> Vector2:
	return Vector2(-sin(yaw), -cos(yaw))


## How far figure `i` trails its slot on the march (Map3DUnitRig.lag).
static func _trail(piece: Map3DPiece, i: int) -> Vector3:
	return piece.lag.lags[i] if not piece.lag.lags.is_empty() else Vector3.ZERO


## Figure `i`'s own place in the piece, world XZ.
static func _place_of(piece: Map3DPiece, i: int) -> Vector2:
	var at: Vector3 = piece.build.node.transform * (piece.build.slots[i] + _trail(piece, i))
	return Vector2(at.x, at.z)
