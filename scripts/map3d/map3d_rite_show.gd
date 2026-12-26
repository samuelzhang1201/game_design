class_name Map3DRiteShow
extends Node3D
## The king's rite before a field battle (docs/design/BATTLE_PARLEY.md §5.3, §6), acted out before the
## crown's line. The king rides from behind his block round its flank to the open ground before it, does
## his part there and rides back:
##   raise   the banneret rides out from his unit to him and salutes; the king answers (INSPIRE) and
##           the crown's lines cheer.
##   pray    he halts facing his men, and for map3d_rite_pray_s nobody moves or cheers.
##   banner  a rider under the realm's flag comes up beside him; INSPIRE, and the lines cheer.
##   strike  he halts facing the enemy, a horn sounds and he gives the order (COMMAND).
##
## It plays the battle snapshot's `rite_shows` (BattleRiteView.show) over the Units layer's live pieces
## and reads no battle state: the kernel did all of it before the show begins, so skipping it changes
## nothing. The king is no double: Map3DKing tells the show where he stands (`stage`) and, while it
## lasts, stands where it answers and plays what it names. Real seconds, a stopped clock too; a left
## click ends it (take_click, through Map3DInput). A show whose row goes (the lines close, the battle
## is over) sends everyone back at once.

const NAME := "RiteShow"

## The show's course: they ride out, do their part, ride back.
enum Phase { OUT, PART, BACK }


## Where the king stands when no show has him, and how he rides, world metres.
class Home:
	var at := Vector2.ZERO
	var yaw := 0.0
	var length := 0.0  ## his horse's, as drawn
	var width := 0.0  ## half of it across
	var gallop := 0.0  ## a second

	func _init(p_at: Vector2, p_yaw: float, half: Vector2, p_gallop: float) -> void:
		at = p_at
		yaw = p_yaw
		length = 2.0 * half.y
		width = half.x
		gallop = p_gallop


## Someone riding round the block: the king, or the bearer of the banner.
class Rider:
	var at := Vector2.ZERO
	var yaw := 0.0
	var moving := false
	var situation := ""  ## what he does halted (Map3DSituations), "" for nothing of his own
	var route := PackedVector2Array()
	var faces := 0.0  ## the yaw he turns to when he is there


var __ctx: Map3DContext
var __cam: Map3DCameraView
var __flags: ArtTable  ## the realms' flags
var __turn := 0.0  ## radians a second a rider turns
var __pieces: Dictionary = {}  ## the layer's live pieces, code -> Map3DPiece
var __pending: Array[BattleMapView.RiteShow] = []  ## the last snapshot's rites not yet shown
var __shown: Dictionary = {}  ## key -> true: every rite shown
var __row: BattleMapView.RiteShow  ## the one that plays, null for none
var __home: Home  ## the king's, as he last told it; null before he has
var __king: Rider
var __bearer: Rider  ## the royal banner's, null in another rite
var __aside := Vector2.ZERO  ## where he rides beside the king
var __bearer_node: Node3D
var __bearer_anim: AnimationPlayer
var __bearer_scale := 1.0
var __bearer_plays := ""  ## the situation his clip was last taken for
var __man: Map3DDuelRider  ## the banneret, null in another rite
var __cheer := Map3DLineCheer.new()
var __phase := Phase.OUT
var __t := 0.0  ## real seconds into the show
var __part_ends := 0.0  ## when the riders turn for home
var __answers_at := INF  ## when the king does his part, INF once he has begun


func _init() -> void:
	name = NAME


## `turn_deg`: how fast a rider turns, degrees a second (the Units layer's).
func bind(ctx: Map3DContext, cam: Map3DCameraView, flags: ArtTable, turn_deg: float) -> void:
	__ctx = ctx
	__cam = cam
	__flags = flags
	__turn = deg_to_rad(turn_deg)


## The battle snapshot's `rite_shows`: one not yet shown plays once its king has his place and his
## block stands drawn.
func apply(shows: Array[BattleMapView.RiteShow], pieces: Dictionary) -> void:
	__pieces = pieces
	__pending = shows.filter(func(row: BattleMapView.RiteShow) -> bool: return not __shown.has(row.key))
	if playing() and not shows.any(func(row: BattleMapView.RiteShow) -> bool: return row.key == __row.key):
		__go_back()
	elif not playing():
		__home = null  # his place by the block of the rite that waits, not by the one he stood with before


func playing() -> bool:
	return __row != null


## The unit the king stands with for a rite that plays or waits to, "" for none: he may have come to
## the battle by himself.
func king_code() -> String:
	if playing():
		return __row.king_code
	return __pending[0].king_code if not __pending.is_empty() else ""


## The king stands at `home` when no show has him; where he is in the one that plays, null for none.
func stage(home: Home) -> Rider:
	__home = home
	return __king


## The figures the show rides besides the king (tests).
func riders() -> Array[Node3D]:
	var out: Array[Node3D] = []
	if __man != null:
		out.append(__man.piece.build.node)
	if __bearer_node != null:
		out.append(__bearer_node)
	return out


## Ends the show now: the king stands at home, the others are freed.
func finish() -> void:
	for node in riders():
		node.queue_free()
	__row = null
	__king = null
	__bearer = null
	__bearer_node = null
	__bearer_anim = null
	__man = null
	__cheer.clear()


## A left click while a rite plays ends it; whether the click was the show's.
func take_click(event: InputEvent) -> bool:
	var mb := event as InputEventMouseButton
	if not playing() or mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	finish()
	return true


func _process(delta: float) -> void:
	if not playing():
		__start()
		return
	var block: Map3DPiece = __pieces.get(__row.king_code)
	__t += delta
	if __t >= __ctx.repo.bal("map3d_rite_show_s") or not Map3DDuelShow.lined(block):
		finish()
		return
	var there := __ride(__king, delta)
	if __bearer != null:
		there = __ride(__bearer, delta) and there
	if __man != null:
		there = there and __t >= __man.stops[-1].at
	match __phase:
		Phase.OUT:
			if there:
				__do_part(block)
		Phase.PART:
			if __t >= __answers_at:
				__answer()
			if __t >= __part_ends:
				__go_back()
		Phase.BACK:
			if there:
				finish()
				return
	__cheer.play(__t)
	__pose()


## Begins the first waiting rite whose block stands drawn, once the king has told his place.
func __start() -> void:
	if __ctx == null or __home == null or __pending.is_empty():
		return
	var row := __pending[0]
	var block: Map3DPiece = __pieces.get(row.king_code)
	if not Map3DDuelShow.lined(block):
		return
	__pending.erase(row)
	__shown[row.key] = true
	__row = row
	__t = 0.0
	__phase = Phase.OUT
	__answers_at = INF
	var face := MapCoords.facing_vector(block.battle.facing_deg)
	var across := Vector2(-face.y, face.x)
	var place := Map3DDuelShow.front(__ctx, block) + face * __bal("map3d_rite_ground_lengths") * __home.length
	var to_men := Map3DUnits.facing_yaw(-face)
	__king = __rider_from(__home.at)
	__send(__king, block, place, Map3DUnits.facing_yaw(face) if row.kind == BattleKingsRite.STRIKE else to_men)
	if row.kind == BattleKingsRite.BANNER:
		__aside = across * __bal("map3d_rite_side_lengths") * __home.length
		__add_bearer()
		if __bearer != null:
			# half a horse further out, so neither hides the other from a line or along it, and turned to
			# the king, so both lines see the banner's face and not its edge
			__send(__bearer, block, place + __aside + face * 0.5 * __home.length, Map3DUnits.facing_yaw(-__aside))
	elif row.man_code != "":
		__add_man(place, across)
	__pose()


## The banneret rides out from the front of his unit, comes round to the king's side (`across`: along
## the lines), the one the king does not ride in on, and halts before him, and the king turns to him:
## seen from either line, neither hides the other.
func __add_man(king_at: Vector2, across: Vector2) -> void:
	var block: Map3DPiece = __pieces.get(__row.man_code)
	if not Map3DDuelShow.lined(block):
		return
	__man = Map3DDuelRider.champion(__ctx, __cam, block, self)
	if __man == null:
		return  # no model to ride (Map3DFormation warned)
	# clear of his first rank, as a champion of the duel is
	var from := Map3DDuelShow.front(__ctx, block) + MapCoords.facing_vector(block.battle.facing_deg) * __man.length
	var rode_in := king_at - (__king.route[-2] if __king.route.size() > 1 else __king.at)
	var side := across if rode_in.dot(across) >= 0.0 else -across
	var halt := king_at + side * (__home.length + __man.length) / 2.0 * (1.0 + __bal("map3d_rite_meet_lengths"))
	var wheels := halt + side * __man.length  # a length further out he wheels toward the king
	var gallop := maxf(__man.gallop, 0.0001)
	var there := from.distance_to(wheels) / gallop
	var turned := there + __bal("map3d_duel_turn_s")
	__man.ride_to(0.0, from)
	__man.ride_to(there, wheels)
	__man.ride_to(turned, wheels)
	__man.ride_to(turned + __man.length / maxf(__man.walk, 0.0001), halt)
	__man.walks_at = turned
	__king.faces = Map3DUnits.facing_yaw(side)


## The bearer of the royal banner sets out with the king, from beside him.
func __add_bearer() -> void:
	__bearer_node = Map3DCommanderFigure.rides_for(__ctx.repo, __flags, __row.realm, self)
	if __bearer_node == null:
		return
	__bearer_anim = Map3DUnits.find_anim(__bearer_node)
	__bearer_scale = Map3DCommanderFigure.battle_scale(__ctx, __cam, __bearer_node)
	__bearer_plays = ""
	__bearer = __rider_from(__home.at + __aside)


func __rider_from(at: Vector2) -> Rider:
	var out := Rider.new()
	out.at = at
	out.yaw = __home.yaw
	return out


## `rider` sets out for `to`, round the flank of `block`, where he turns to `faces`.
func __send(rider: Rider, block: Map3DPiece, to: Vector2, faces: float) -> void:
	var face := MapCoords.facing_vector(block.battle.facing_deg)
	var across := Vector2(-face.y, face.x)
	var box := [INF, -INF, -INF, INF]  # its flank files' outsides, its front, its rear
	for group: Map3DPiece.Group in block.battle.groups:
		var at := Map3DBattleGroups.stand_xz(__ctx, block, group)
		var half: Vector2 = group.figure.build.extent * group.figure.build.node.global_basis.get_scale().x
		box = [minf(box[0], at.dot(across) - half.x), maxf(box[1], at.dot(across) + half.x),
			maxf(box[2], at.dot(face) + half.y), minf(box[3], at.dot(face) - half.y)]
	rider.route = Map3DCommanderWay.route(rider.at, to, face, box[0], box[1], box[2], box[3],
		__home.width + __bal("map3d_commander_flank_gap") * __home.length, 0.0, __bal("map3d_commander_about_face") * __home.length)
	if rider.route.is_empty():  # no clear way: he is there at once
		rider.at = to
		rider.yaw = faces
	rider.faces = faces
	rider.situation = ""


## One frame of `rider`'s way; whether he is there and has turned.
func __ride(rider: Rider, delta: float) -> bool:
	var rode := Map3DCommanderWay.ride(rider.at, rider.yaw, rider.route, rider.faces, __pace() * delta, __turn * delta)
	rider.moving = rider.at.distance_to(rode[0]) > 0.0
	rider.at = rode[0]
	rider.yaw = rode[1]
	rider.route = rode[2]
	return rider.route.is_empty() and absf(angle_difference(rider.yaw, rider.faces)) < 0.01


## How fast the king and the bearer ride, world metres a second.
func __pace() -> float:
	return __home.gallop * __bal("map3d_rite_ride_pace")


## Everyone is there: the banneret salutes first, and the king answers.
func __do_part(block: Map3DPiece) -> void:
	__phase = Phase.PART
	__answers_at = __t
	__part_ends = __t + __bal("map3d_rite_pray_s" if __row.kind == BattleKingsRite.PRAY else "map3d_rite_part_s")
	if __man != null:
		__man.act(__t, "SALUTE")
		__answers_at += __man.clip_s("SALUTE")
		__part_ends += __man.clip_s("SALUTE")
	if __row.kind == BattleKingsRite.STRIKE:
		Map3DUnitSound.parley_call(__ctx.repo, __cam.camera, block.node(), "HORN")


## The king does his part; the lines cheer a banneret and the banner.
func __answer() -> void:
	__answers_at = INF
	if __row.kind == BattleKingsRite.PRAY:
		return
	if __row.kind == BattleKingsRite.STRIKE:
		__king.situation = Map3DSituations.KING_COMMANDING
		return
	__king.situation = Map3DSituations.KING_INSPIRING
	for code in __row.line_codes:
		var piece: Map3DPiece = __pieces.get(code)
		if Map3DDuelShow.lined(piece):
			__cheer.add(__ctx.repo, piece, code, __t)
	Map3DUnitSound.parley_call(__ctx.repo, __cam.camera, (__pieces[__row.king_code] as Map3DPiece).node(), "CHEER")


## Everyone rides back to where he came from.
func __go_back() -> void:
	var block: Map3DPiece = __pieces.get(__row.king_code)
	if __phase == Phase.BACK or not Map3DDuelShow.lined(block):
		return
	__phase = Phase.BACK
	__answers_at = INF
	__send(__king, block, __home.at, __home.yaw)
	if __bearer != null:
		__send(__bearer, block, __home.at + __aside, __home.yaw)
	if __man != null:
		__man.walks_at = INF
		var turned := __t + __bal("map3d_duel_turn_s")
		var home := __man.stops[0].xz
		var halt := __man.place(__t).xz
		__man.ride_to(turned, halt)
		__man.ride_to(turned + halt.distance_to(home) / maxf(__man.gallop, 0.0001), home)


## The show's own figures stood and played as they are now (the king plays himself: Map3DKing).
func __pose() -> void:
	var repo := __ctx.repo
	if __man != null:
		__man.play(repo, __t, __man.stand(__ctx, __t))
	if __bearer == null:
		return
	__bearer_node.transform = Transform3D(Basis(Vector3.UP, __bearer.yaw).scaled(Vector3.ONE * __bearer_scale),
		Vector3(__bearer.at.x, __ctx.height_at(__bearer.at), __bearer.at.y))
	var situation := Map3DSituations.COMMANDER_GALLOP if __bearer.moving else Map3DSituations.COMMANDER_STANDING
	if __bearer_anim == null:
		return
	if __bearer_plays != situation:
		__bearer_plays = situation
		var row := Map3DAnimator.row_of(repo.map3d_animation, situation)
		var clip := Map3DAnimator.clip_named(__bearer_anim, row.action)
		if clip == "":
			return
		Map3DAnimator.play(__bearer_anim, clip, row.blend_s)
		var own := __bal("map3d_commander_gallop_stride_m") * __bearer_scale / __bearer_anim.get_animation(clip).length
		__bearer_anim.speed_scale = __pace() / own if __bearer.moving else 1.0


func __bal(key: String) -> float:
	return __ctx.repo.bal(key)
