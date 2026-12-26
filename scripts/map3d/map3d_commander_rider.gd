class_name Map3DCommanderRider
extends Node3D
## A unit's mounted commander on the map: one rider under his realm's banner, alone and centred ahead
## of his unit's first rank; in a battle, close BEHIND THE MIDDLE OF HIS OWN REAR RANK, forming,
## standing off, fighting and breaking alike: his place is measured from his men as they are drawn,
## so he moves with the block. He RIDES to it round his unit's flank. He is a child of the unit's
## piece (Map3DUnitDress.sync hangs him there), so he is shown, hidden and freed with it; each frame
## he reads the piece and stands, sizes and plays himself. He is no formation slot, no figure of the
## piece and no number: neither the kernel nor the save knows him. Never reaches for the session.

const NAME := "Commander"
const PICK_TOP := &"commander_pick_top"  ## on his meshes: the height (mesh metres) a click's ray tests him to


## What he plays in one situation: its row (map3d_animation.csv) and the clip that is on his player.
class Clip:
	var action := ""
	var blend_s := 0.0
	var played := ""  ## the clip's name on the player; "" when it has none

	func _init(row: FigureClip, anim: AnimationPlayer) -> void:
		action = row.action
		blend_s = row.blend_s
		played = Map3DAnimator.clip_named(anim, action)


## Where a rider stood and the way he was turned, in the world.
class Stand:
	var at := Vector2.ZERO  ## XZ
	var yaw := 0.0

	func _init(p_at: Vector2, p_yaw: float) -> void:
		at = p_at
		yaw = p_yaw


var _repo: DataRepository
var _ctx: Map3DContext
var _cam: Map3DCameraView  ## the view his scale follows (Map3DLayerUnits.cam)
var _game: Map3DGameView  ## his unit's battle, read off the game (Map3DLayerUnits.game)
var _layer: Map3DLayerUnits  ## the layer his piece hangs in: told when he may stand elsewhere (stir)
var _piece: Map3DPiece  ## the unit's live piece (Map3DUnitBuild.pieces[code])
var _code := ""
var _gallops := false  ## his unit's arm rides (army_art.csv commander_gallops)
var _figure: Node3D
var _anim: AnimationPlayer
var _half := Vector2.ZERO  ## his own half extents, model metres
var _height := 1.0  ## his model box's height, banner tip included
var _stood: Array = []  ## what he was last stood from
var _rest: Array = []  ## what he last stood by outside a battle: while it is the same nothing is worked out
var _seen := false  ## his piece's players ran when he was last stood
var _clips: Dictionary[String, Clip] = {}  ## by situation
var _turn := 0.0  ## radians a second he turns on a ride (the Units node's turn_deg_per_s)
var _at := Vector2.ZERO  ## where he is drawn, in his piece's flat frame (x, z)
var _yaw := 0.0  ## the way he is turned there
var _route := PackedVector2Array()  ## the corners still ahead of him on a ride, the last his place
var _moving := false  ## on a ride, or still turning to his facing at its end
var _keeping := false  ## he covered a walk's ground last frame: he keeps with a place that moves
var _gait := Map3DSituations.COMMANDER_WALK  ## the gait he rides on this frame: its situation (map3d_animation.csv)
var _hurry := false  ## on a long way round while his men walk in, galloped and timed to them (Map3DCommanderWay.hurry_speed)
var _pace := 0.0  ## that gait's own pace, model metres a second
var _drawn := false  ## he stands somewhere: a new place is RIDDEN to, never appeared at
var _sized: Array = []  ## the scales `_at` was measured in
var _state: GameState  ## the state he last stood under: a swapped one (a loaded save) rides nobody
var _from: Stand  ## where the rider of the piece this one replaced stood; null once he rides on from there
var _joining := false  ## he is riding to his block for the first time, and it is still walking to its own place
var _anchor := Vector2.ZERO  ## where his battle block's root stood, world xz
var _afoot: Map3DPiece.Walker  ## he goes with his men on the march (`_march`); null while he stands or rides
var _march_to := Vector2.ZERO  ## where his place ahead of them was last frame, world xz
var _middle := Vector2.ZERO  ## where their middle was
var _bearing := 0.0  ## and the way it lies from their middle: it goes round them, never through
var _men: Dictionary[int, Vector2] = {}  ## where his block's men stood when he last did (_stands_of)


## Whether a unit's piece gets the figure: a commander is appointed and it is not the king's own
## unit, whose rider is the king himself.
static func leads(reg: Unit, state: GameState) -> bool:
	if state == null or reg.is_royal:
		return false
	return UnitRoster.commander_of(state, reg.regiment_code) != ""


## How far ahead of the first rank's front his centre stands, world metres at his scale `k`:
## `gap` of his own lengths clear, then half his length (`half_len`, model metres).
static func lead_m(half_len: float, gap: float, k: float) -> float:
	return half_len * (1.0 + 2.0 * gap) * k


## A battle block's first rank: its front edge at the block's middle, as an offset from the
## points' origin. `points` are the figures' places, `reaches` how far each reaches ahead of its
## place, `face` the unit's facing (a unit vector), all in one flat frame.
static func front_of(points: PackedVector2Array, reaches: PackedFloat32Array, face: Vector2) -> Vector2:
	var across := Vector2(-face.y, face.x)
	var front := -INF
	var lo := INF
	var hi := -INF
	for i in points.size():
		front = maxf(front, points[i].dot(face) + reaches[i])
		lo = minf(lo, points[i].dot(across))
		hi = maxf(hi, points[i].dot(across))
	return face * front + across * (lo + hi) * 0.5 if not points.is_empty() else Vector2.ZERO


## A block's rear: the back of its rearmost rank, at the block's middle, as an offset from the
## points' origin. `tails` is how far each figure reaches behind its place; the frame is front_of's.
static func rear_of(points: PackedVector2Array, tails: PackedFloat32Array, face: Vector2) -> Vector2:
	return front_of(points, tails, -face)


## How far behind the rear rank his ground ends, world metres: `map3d_commander_rear_gap` of his own
## lengths clear, and his length.
func room_m() -> float:
	return 2.0 * _half.y * (1.0 + _repo.bal("map3d_commander_rear_gap")) * _scale_m(true)


## His model's scale as drawn, world metres: in a `battle` a man among men, outside one as large
## as his unit's piece.
func _scale_m(battle: bool) -> float:
	return Map3DUnits.scale_for(_repo, _repo.bal("map3d_fov_deg"), _cam.view_size.y,
		Map3DGeometry.distance_for_bar(_repo, _ctx.meta, _repo.bal("map3d_zoom_start_scale"), _cam.view_size.y),
		_height, _repo.bal("map3d_commander_size") * (1.0 if battle else _repo.bal("map3d_piece_size")))


## His march clip's rate so his hooves keep his unit's ground: the men play `pace` times a clip
## of `arm_clip_s` that walks `arm_stride` model metres at scale `arm_k`; his loop of `clip_s`
## walks `stride` at `k`. 1 when a measure is missing.
static func march_rate(pace: float, arm_stride: float, arm_clip_s: float, arm_k: float,
		stride: float, clip_s: float, k: float) -> float:
	if arm_stride <= 0.0 or arm_clip_s <= 0.0 or stride <= 0.0 or k <= 0.0:
		return 1.0
	return pace * arm_stride / arm_clip_s * arm_k / k * clip_s / stride


## Hangs, keeps or frees the commander of `piece` (a piece of the Units layer, in the tree) for
## its roster row `reg`; `flags` is the layer's realm flag table.
static func sync(repo: DataRepository, piece: Map3DPiece, reg: Unit, flags: ArtTable) -> void:
	var root := piece.build.node
	var layer := root.get_parent() as Map3DLayerUnits if root != null else null
	if layer == null or layer.ctx == null:
		return
	var rider := root.get_node_or_null(NAME) as Map3DCommanderRider
	if not leads(reg, layer.game.state()):
		if rider != null:
			rider.free()
		return
	if rider == null:
		var scene := Map3DAssetCache.scene(Map3DCommanderFigure.SCENE)
		if scene == null:
			Map3DWorldLoader.warn_once("commander", "map3d units: no model at " + Map3DCommanderFigure.SCENE)
			return
		rider = Map3DCommanderRider.new()
		rider.name = NAME
		rider._figure = scene.instantiate() as Node3D
		rider.add_child(rider._figure)
		rider._anim = Map3DUnits.find_anim(rider._figure)
		rider._half = Map3DUnits.stand_extent(rider._figure)
		rider._height = Map3DUnits.model_size(rider._figure).y
		# a click picks him by his horse and body, not by the air round his banner (Map3DPicker.ray_depth)
		var head := Map3DUnitRig.head_m(repo, rider._figure, rider._height)
		for mi: MeshInstance3D in Map3DUnits.meshes(rider._figure):
			mi.set_meta(PICK_TOP, (Map3DUnitRig.local_to(rider._figure, mi).affine_inverse() * Vector3(0.0, head, 0.0)).y)
		rider.visible = false  # his piece is not seated yet: he stands, and is first seen, on the next frame
		root.add_child(rider)  # no owner: never saved into the authored scene
		# a piece REPLACED in this refresh (a block gone into its battle, or out of it) is freed as the
		# frame ends: its rider says where he stood, and this one rides on from there
		for old: Node in layer.get_children():
			var was := old.get_node_or_null(NAME) as Map3DCommanderRider if old.is_queued_for_deletion() else null
			if was != null and was._drawn and was._code == reg.regiment_code and was.is_visible_in_tree():
				rider._from = Stand.new(Vector2(was.global_position.x, was.global_position.z), was.global_rotation.y)
				rider._state = was._state
	rider._repo = repo
	rider._ctx = layer.ctx
	rider._game = layer.game
	rider._cam = layer.cam
	rider._layer = layer
	rider._piece = piece
	rider._code = reg.regiment_code
	rider._turn = deg_to_rad(layer.turn_deg_per_s)
	rider._gallops = repo.figure_art(piece.build.model).commander_gallops
	rider._stood = []
	rider._rest = []
	Map3DCommanderFigure.set_flag(rider._figure,
		Map3DNationalFlag.texture_for(repo, flags, reg.kingdom_code))
	Map3DCommanderFigure.set_tint(rider._figure, repo, reg.kingdom_code)


## The commander of `piece`, null when it has none (tests, the bench).
static func of_piece(piece: Map3DPiece) -> Map3DCommanderRider:
	var root := piece.build.node if piece != null else null
	return root.get_node_or_null(NAME) as Map3DCommanderRider if root != null else null


## The player of his clips.
func player() -> AnimationPlayer: return _anim


func _process(delta: float) -> void:
	stand(delta)


## Stands, sizes and plays him from his unit's piece as it is drawn now; `delta` real seconds of
## his ride (view time: it runs on a stopped clock too, as the figures' walk into a battle).
func stand(delta := 0.0) -> void:
	var root := get_parent() as Node3D
	if root == null or not root.is_visible_in_tree():
		Map3DAnimator.run(_anim, false)  # hidden with his piece (symbol mode, a hidden view): his clip stops too
		_drawn = false  # and shown again he stands where he belongs
		_moving = false
		_keeping = false
		_hurry = false
		_from = null
		return
	var battle := _piece.in_battle()
	var st := _game.state()
	if not battle and _drawn and not _moving:  # he stands before a unit outside a battle, and rides nowhere
		if not _piece.lag.running and not _seen:
			return  # off the view: he goes with his piece, and is stood when it comes back
		var rest := [root.transform, _piece.clip.action, _piece.lag.pace_key, _piece.turn == null, _cam.view_size, st, _piece.lag.running]
		if rest == _rest:
			return
		_rest = rest
	else:
		_rest = []
	if _layer != null:
		_layer.stir()
	_seen = _piece.lag.running
	var fight := battle and st != null and BattlePresentation.unit_phase(_repo, st, Battle.of(st, _code), _code) == "fight"
	if not battle and st == _state and _from == null and _drawn and not _moving and _piece.lag.running \
			and not _piece.seat.key.is_empty() and (_afoot != null or not _piece.lag.men.is_empty()):
		_march(root, delta)
		Map3DAnimator.run(_anim, true)
		return
	_afoot = null
	if st != _state:  # a swapped state (a loaded save): he stands where he belongs at once
		_state = st
		_drawn = false
		_from = null
	# a battle block whose figures walk to their points: he comes in
	# with them, at their gait — the gallop where his unit's arm gallops in, else the walk
	visible = not battle or not _piece.battle.groups.is_empty()
	_pace = _gait_m(_gallops and battle and not fight and _piece.battle.easing)
	if not visible:
		_drawn = false
		_moving = false
		_keeping = false
		_hurry = false
		_from = null  # not drawn in between: no ride from where the old piece's rider stood
	else:
		var k := _scale_m(battle)
		var root_k := root.transform.basis.get_scale().x
		if _sized != [k, root_k]:  # a window resized: his place is measured anew, not ridden to
			_sized = [k, root_k]
			_drawn = false
		var key := [root.transform, _piece.extent(), k]
		var was := global_position
		var measured := _drawn and delta > 0.0
		if battle or key != _stood or not _drawn or _moving:  # a pan moves none of it; a battle block's figures move under him
			_stood = key
			_place(root, battle, fight, k, root_k, delta)
		if _moving:  # his gait, its hooves keeping the ground he covers this frame
			_play(_gait, clampf(Vector2(global_position.x - was.x, global_position.z - was.z).length() / delta / (_pace * k),
				_repo.bal("map3d_unit_anim_min"), _repo.bal("map3d_unit_anim_max")) if measured else _repo.bal("map3d_commander_ride_pace"))
		elif Map3DUnitTurn.turning(_piece):  # his men step round where they stand: his horse walks round with them
			_play(Map3DSituations.COMMANDER_WALK, 1.0)
		else:
			var clip := Map3DSituations.commander(_piece.clip.action, _piece.in_battle(), _gallops, fight)
			var pace_key: Array = _piece.lag.pace_key
			_play(clip, 1.0 if clip in [Map3DSituations.COMMANDER_STANDING, Map3DSituations.COMMANDER_FIGHTING] or pace_key.size() != 2 or not bool(pace_key[1]) else march_rate(
				float(pace_key[0]), _piece.build.stride_m, _piece.build.clip_s, root_k,
				_repo.bal("map3d_commander_gallop_stride_m" if _gallops else "map3d_commander_walk_stride_m"),
				_clip_s(clip), k))
	Map3DAnimator.run(_anim, visible and _piece.lag.running)


## Outside a battle, his men on their feet (Map3DMarchMen): he goes as they do, to his place ahead of
## them, only the way he faces and with his horse's legs on the ground he covers, until all stand.
func _march(root: Node3D, delta: float) -> void:
	visible = true
	var k := _scale_m(false)
	var root_k := root.transform.basis.get_scale().x
	var lead := _lead_place(k / root_k) * root_k
	var centre: Vector2 = _piece.seat.key[0]
	var ahead := float(_piece.seat.key[1])  # the way his men's crowd lies
	var own := _gait_m(_gallops) * k
	var clock := _game.clock_speed()
	if _afoot == null:
		_bearing = ahead
		_middle = centre
	elif delta > 0.0 and clock > 0:
		_bearing = rotate_toward(_bearing, ahead, _repo.bal("map3d_march_wheel_share") * maxf(own * clock, centre.distance_to(_middle) / delta) / lead.length() * delta)
		_middle = centre
	var out := Basis(Vector3.UP, _bearing) * lead
	var place := centre + Vector2(out.x, out.z)
	if _afoot != null and _march_to.distance_to(place) > 4.0 * lead_ahead_m():
		_afoot.xz = place  # his piece was set down elsewhere
		_march_to = place
	if _afoot == null:
		_afoot = Map3DPiece.Walker.new(Vector2(global_position.x, global_position.z), ahead + _yaw,
			Map3DMarchLag.tau(_code, -1, _repo.bal("map3d_march_lag_min_s"), _repo.bal("map3d_march_lag_max_s")))
		_march_to = place
	var halted := _piece.lag.men.is_empty() and is_zero_approx(angle_difference(_bearing, ahead))
	if delta > 0.0 and clock > 0:
		Map3DMarchMen.follow(_repo, _afoot, place, (place - _march_to) / (delta * clock), ahead, own, not halted, delta * clock)
		_march_to = place
		var rate := _afoot.moved / delta / own
		if rate > 0.0 or _afoot.turns:
			_play(_gait, maxf(rate, Map3DMarchMen.TREAD * clock if _afoot.turns else 0.0))
		elif halted:
			_play(Map3DSituations.commander(_piece.clip.action, false, _gallops, false), 1.0)
	else:
		_play(Map3DSituations.commander(_piece.clip.action, false, _gallops, false), 1.0)
	var at := root.global_transform.affine_inverse() * Vector3(_afoot.xz.x, root.global_position.y, _afoot.xz.y)
	_at = Vector2(at.x, at.z)
	_yaw = _afoot.yaw - ahead
	transform = Transform3D(Basis(Vector3.UP, _yaw).scaled(Vector3.ONE * k / root_k), Vector3(_at.x, 0.0, _at.y))
	Map3DUnitRig.plant_figs(_repo, _ctx.height_at, root, _piece.height_m(), [self])
	if _afoot.there and halted:
		_afoot = null


## His place ahead of his men's first rank outside a battle, in the piece's own frame, at `k` times its scale.
func _lead_place(k: float) -> Vector3:
	var points := PackedVector2Array()
	var reaches := PackedFloat32Array()
	for slot: Vector3 in _piece.build.slots:
		points.append(Vector2(slot.x, slot.z))
		reaches.append(_piece.build.figure_extent.y)
	var ahead := Vector2(0.0, -1.0)
	var at := front_of(points, reaches, ahead) + ahead * lead_m(_half.y, _repo.bal("map3d_commander_gap"), k)
	return Vector3(at.x, 0.0, at.y)


## His figure handed to `layer` as his piece is freed, to ride off the field with his men
## (Map3DRally.leave), at his march's own pace.
func let_go(layer: Node3D) -> Map3DRally.Leaver:
	set_process(false)
	var pace := _gait_m(_gallops)
	_figure.reparent(layer)
	var man := Map3DRally.Leaver.new(_figure, _anim)
	man.clip = Map3DAnimator.clip_named(_anim, Map3DAnimator.row_of(_repo.map3d_animation, _gait).action)
	man.speed = pace * _figure.global_basis.get_scale().x
	return man


## How far before his unit's front he stands outside a battle, world metres.
func lead_ahead_m() -> float:
	return lead_m(_half.y, _repo.bal("map3d_commander_gap"), _scale_m(false))


## How far he and his horse reach from his place outside a battle, world metres.
func reach_m() -> float:
	return maxf(_half.x, _half.y) * _scale_m(false)


## Whether he is on a ride (or still turning to his facing at its end).
func riding() -> bool:
	return _moving


## Where the ground under him is kept clear (Map3DUnitGround.boxes), world XZ: where he stands;
## on the frame his piece is rebuilt, before he is seated and seen, where the rider he replaces
## stood, so the crown he stands on never shows for that frame; [] when he is not drawn.
func clear_at() -> Array[Vector2]:
	if is_visible_in_tree():
		return [Vector2(global_position.x, global_position.z)]
	var root := get_parent() as Node3D
	if _from != null and root != null and root.is_visible_in_tree():
		return [_from.at]
	return []


## Sets the gait he rides at (`_gait`: the gallop or the walk) and returns its own pace,
## model metres a second: its measured stride over its clip's length.
func _gait_m(gallop: bool) -> float:
	_gait = Map3DSituations.COMMANDER_GALLOP if gallop else Map3DSituations.COMMANDER_WALK
	return _repo.bal("map3d_commander_gallop_stride_m" if gallop else "map3d_commander_walk_stride_m") / maxf(_clip_s(_gait), 0.0001)


## His place in the piece's own flat frame (x right, z to the rear, the front −z; a battle block's
## root is upright and unscaled at the unit's place): centred ahead of the first rank; in a battle
## block, centred behind the rear rank as it is drawn, `map3d_commander_rear_gap` of his lengths
## clear of it. A block that turns to leave turns about in its ranks, and he turns where he stands.
## Ridden to from where he stands (Map3DCommanderWay), then planted on his own ground like every
## figure (Map3DUnitRig.plant).
func _place(root: Node3D, battle: bool, fight: bool, k: float, root_k: float, delta: float) -> void:
	var face := Vector2(0.0, -1.0)
	var look := face
	var points := PackedVector2Array()
	var reaches := PackedFloat32Array()
	var tails := PackedFloat32Array()
	var sides := PackedFloat32Array()
	var stands := PackedVector2Array()  # a battle block: where each figure will stand
	if battle:
		face = MapCoords.facing_vector(_piece.battle.lay_deg)
		look = MapCoords.facing_vector(_piece.battle.facing_deg)
		var here := Vector2(root.global_position.x, root.global_position.z)
		if _drawn and here != _anchor:  # the block's root went to its unit's new place: he keeps his ground
			_at -= here - _anchor
			_route = PackedVector2Array()
		_anchor = here
		for group: Map3DPiece.Group in _piece.battle.groups:
			var b := group.figure.build
			var at := b.node.global_position
			var figure_k := b.node.global_basis.get_scale().x
			stands.append(Map3DBattleGroups.stand_xz(_ctx, _piece, group) - here)
			# his men out on their ride come back to their places: he waits behind those
			points.append(stands[-1] if group.figure.figure.rider != null else Vector2(at.x, at.z) - here)
			reaches.append(-b.bounds_model.position.z * figure_k)
			tails.append(b.bounds_model.end.z * figure_k)
			sides.append(b.extent.x * figure_k)
	else:  # his men's places, not the piece's half extent: a crowd need not straddle its middle
		for slot: Vector3 in _piece.build.slots:
			points.append(Vector2(slot.x, slot.z))
			reaches.append(_piece.build.figure_extent.y)
			tails.append(_piece.build.figure_extent.y)
			sides.append(_piece.build.figure_extent.x)
	var across := Vector2(-face.y, face.x)
	var front := front_of(points, reaches, face)
	var length := 2.0 * _half.y * k / root_k  # his own, in this frame's metres
	var side := _half.x * k / root_k + _repo.bal("map3d_commander_flank_gap") * length  # his lane past a flank file
	var goal := front + face * lead_m(_half.y, _repo.bal("map3d_commander_gap"), k) / root_k
	if battle:
		var behind := face * lead_m(_half.y, _repo.bal("map3d_commander_rear_gap"), k) / root_k
		goal = rear_of(points, tails, face) - behind
		if _piece.battle.aside != 0:  # horse come round behind his men: he goes to their flank, level with the rear rank
			var wide := 0.0
			for i in stands.size():
				wide = maxf(wide, stands[i].dot(across) * _piece.battle.aside + sides[i])
			goal += face * length + across * (_piece.battle.aside * (wide + side) - goal.dot(across))
		var there := rear_of(stands, tails, face) - behind
		var coming := there.dot(face) < goal.dot(face)  # his men walk back toward him
		_joining = _piece.battle.marching and (_joining or _from != null) \
			and (coming or _from != null or not _route.is_empty() or _at.distance_to(goal) > length)
		if _joining and coming:
			goal = there  # he rides to where they will stand, not under their feet
	var goal_yaw := Map3DUnits.facing_yaw(look)
	var before := _at
	var carried := _drawn and battle and _from == null and not _joining and _route.is_empty() and _piece.battle.marching
	if carried:  # his block walks with him at his place: he goes with it, step for step, turned as his men are
		var step := _step_of(_piece.battle.groups)
		# and a share of each step the nearer to it, when the rear rank walks faster or slower than the rest
		_at = (_at + step).move_toward(goal, _repo.bal("map3d_commander_keep_share") * step.length())
		goal_yaw = _piece.battle.groups[0].figure.figure.at.yaw
		_pace = _gait_m(_gallops)
	_men.clear()
	if battle:
		_men = _stands_of(_piece.battle.groups)
	if _from != null:  # handed over by the rider of the piece this one replaced
		var stood := root.global_transform.affine_inverse() * Vector3(_from.at.x, root.global_position.y, _from.at.y)
		_at = Vector2(stood.x, stood.z)
		_yaw = _from.yaw - root.global_rotation.y
		_route = PackedVector2Array()
		_drawn = true
		_from = null
	var far := not _drawn
	if _drawn and not carried and (_at if _route.is_empty() else _route[-1]).distance_to(goal) > 0.001 * length \
			and (not _route.is_empty() or _keeping or _at.distance_to(goal) >= _repo.bal("map3d_commander_ride_min") * length):
		# a new place: ridden to round a flank. One nearer than `map3d_commander_ride_min` of
		# his lengths does not move him, unless he is riding already (his block walking to new
		# points: he keeps with it).
		# the block's box (left, right, front, back): the outsides of its flank files, its first
		# rank's front and its rear rank's back, as its men are drawn
		var box: Array = [INF, -INF, front.dot(face), INF]
		for i in points.size():
			box[0] = minf(box[0], points[i].dot(across) - sides[i])
			box[1] = maxf(box[1], points[i].dot(across) + sides[i])
			box[3] = minf(box[3], points[i].dot(face) - tails[i])
		# and with where they will STAND: a file or rank walking out to its place never comes over
		# the lane he rides (overrun he would have no way, and jump)
		var wide := box.duplicate()
		for i in stands.size():
			wide = [minf(wide[0], stands[i].dot(across) - sides[i]), maxf(wide[1], stands[i].dot(across) + sides[i]),
				maxf(wide[2], stands[i].dot(face) + reaches[i]), minf(wide[3], stands[i].dot(face) - tails[i])]
		# clear of the flank files by his lane's gap, of the ranks by his own half length
		var way := func(b: Array) -> PackedVector2Array:
			return Map3DCommanderWay.route(_at, goal, face, b[0], b[1], b[2], b[3], side, 0.5 * length, _repo.bal("map3d_commander_about_face") * length)
		_route = way.call(wide)
		if _route.is_empty():  # his place, or he, lies inside that: round the men as they are drawn
			_route = way.call(box)
		far = _route.is_empty()
	if far:  # a first sight, or no clear way round: stood at his place at once
		_at = goal
		_yaw = goal_yaw
		_route = PackedVector2Array()
		_drawn = true
	if far or not carried:
		before = _at
	var speed := _repo.bal("map3d_commander_ride_pace") * _pace * k / root_k  # his gait's ride, this frame's metres a second
	if not carried and battle and not fight and _gait == Map3DSituations.COMMANDER_WALK:
		# a long way round while his men walk in: at the walk he would lap
		# them and stand after they do, so he gallops it and takes his place as they take theirs
		var left_m := 0.0
		var from := _at
		for corner: Vector2 in _route:
			left_m += from.distance_to(corner)
			from = corner
		_pace = _gait_m(true)
		var run := _pace * k / root_k
		var fast := Map3DCommanderWay.hurry_speed(left_m, _stand_in(), speed, run * _repo.bal("map3d_commander_hurry_pace"), run,
			_repo.bal("map3d_commander_hurry_far") * length, _hurry)
		_hurry = _hurry or fast > speed
		if fast <= speed:  # his walk: all of a short way, the end of a long one
			_pace = _gait_m(false)
		if _hurry:
			speed = fast
	else:  # galloping in beside an arm that gallops: if they stand before him he comes on at the gallop
		_hurry = not carried and battle and not fight and _gait != Map3DSituations.COMMANDER_WALK
	var rode := Map3DCommanderWay.ride(_at, _yaw, _route, goal_yaw, speed * delta, _turn * delta)
	_at = rode[0]
	_yaw = rode[1]
	_route = rode[2]
	# keeping with a place that walks on at a pace his walk can play (a slower drift he lets go, and
	# catches up when it is far enough); still riding: that, corners ahead, or his turn to his facing
	_keeping = before.distance_to(_at) > maxf(0.0001 * length, _repo.bal("map3d_unit_anim_min") * _pace * k / root_k * delta)
	_moving = _keeping or not _route.is_empty() or absf(angle_difference(_yaw, goal_yaw)) > 0.001
	_hurry = _hurry and _moving
	transform = Transform3D(Basis(Vector3.UP, _yaw).scaled(Vector3.ONE * k / root_k), Vector3(_at.x, 0.0, _at.y))
	Map3DUnitRig.plant_figs(_repo, _ctx.height_at, root, _piece.height_m(), [self])


## Where each man of his battle block is drawn, world XZ, by the man's instance id.
static func _stands_of(groups: Array[Map3DPiece.Group]) -> Dictionary[int, Vector2]:
	var out: Dictionary[int, Vector2] = {}
	for group in groups:
		if group.figure.figure.at != null and not group.figure.figure.step_up and group.figure.figure.rider == null:
			out[group.figure.get_instance_id()] = group.figure.figure.at.xz
	return out


## The ground his block has covered since he last stood: the mean of its men's, those stepping up
## into a fallen man's place left out.
func _step_of(groups: Array[Map3DPiece.Group]) -> Vector2:
	var now := _stands_of(groups)
	var sum := Vector2.ZERO
	var n := 0
	for id in now:
		if _men.has(id):
			sum += now[id] - _men[id]
			n += 1
	return sum / n if n > 0 else Vector2.ZERO


## The seconds until his battle block's figures stand on their points (0 once they do): the longest
## walk still under way, on the walks' own clock (Map3DBattleGroups.walk_figure).
func _stand_in() -> float:
	var left := 0.0
	for group: Map3DPiece.Group in _piece.battle.groups:
		var fig := group.figure.figure
		var walk := fig.walk
		if fig.walking and walk != null:
			left = maxf(left, walk.t0 + walk.s - _piece.battle.clock)
	return left


## His clip for `situation`.
func _clip_of(situation: String) -> Clip:
	if not _clips.has(situation):  # looked up once, not every frame
		_clips[situation] = Clip.new(Map3DAnimator.row_of(_repo.map3d_animation, situation), _anim)
	return _clips[situation]


## The length of his clip for `situation`, seconds (0 with none).
func _clip_s(situation: String) -> float:
	var clip := _clip_of(situation)
	return _anim.get_animation(clip.played).length if clip.played != "" else 0.0


## Plays his clip for `situation` at `rate`, from his own hashed phase of it.
func _play(situation: String, rate: float) -> void:
	if _clip_s(situation) <= 0.0:
		return
	var clip := _clip_of(situation)
	if _anim.current_animation != clip.played:
		Map3DAnimator.play_from(_anim, clip.played, clip.blend_s, Map3DMarchLag.unit(_code + "|commander|" + clip.action))
	_anim.speed_scale = rate
