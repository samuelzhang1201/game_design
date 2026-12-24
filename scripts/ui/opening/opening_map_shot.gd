class_name OpeningMapShot
extends OpeningShotKind
## One shot of the opening on the game's own 3D map (OpeningFilm.KIND_MAP): a field the
## kernel staged (Kernel.staged_field), drawn by the map as it draws any battle, under the
## shot's hour and weather, the camera on the shot's path. The map is lent to it (TitleRealm.lend): it
## feeds the view and places its camera, and hands back what it set.

## The layers a picture shows none of: the map's lines (borders, supply, routes) and its
## markers (the settlements' dots, which stand in a row on a level horizon).
const HIDDEN: Array[String] = ["Lines", "Markers"]

var __view: Map3DView
var __near := Vector2.ZERO   ## the middle of the near line (the player's), world XZ
var __way := Vector2.UP     ## from the near line to the far one, world XZ


## Shows `field` (a staged reign) on `view` for `shot`. False, with nothing changed, when
## the field holds no battle of the player's to look at.
func begin(view: Map3DView, data: DataRepository, field: GameState, shot: OpeningFilm.Shot) -> bool:
	var ctx := view.context()
	if ctx == null or field == null or not __find_lines(ctx, data, field):
		return false
	__view = view
	view.feed(func() -> GameState: return field, func() -> int: return 1, func() -> float: return 0.0)
	view.apply_battle_snapshot(BattlePresentation.map_snapshot(data, field, data.resolve_realm("player_realm")))
	for layer: String in HIDDEN:
		view.set_layer_visible(layer, false)
	Map3DDaylight.hold(shot.hour)
	view.hold_weather(shot.weather)
	frame(shot, 0.0)
	return true


## The camera `t` seconds into `shot`.
func frame(shot: OpeningFilm.Shot, t: float) -> void:
	var key := shot.pose_at(t)
	if __view == null or key == null:
		return
	var right := Vector2(-__way.y, __way.x)
	var facing := rad_to_deg(atan2(-__way.x, -__way.y))   # the yaw that looks along the way
	__view.place_camera(__near + __way * key.along_m + right * key.across_m, key.distance_m,
		facing + key.yaw_deg, key.tilt_deg)


## Hands the map back: no battle drawn on it, its lines and markers shown, the hour and the weather let go. Whose reign
## it draws next is the lender's to feed.
func end() -> void:
	if __view == null:
		return
	Map3DDaylight.hold(-1.0)
	__view.hold_weather("")
	for layer: String in HIDDEN:
		__view.set_layer_visible(layer, true)
	__view.apply_battle_snapshot({})
	__view = null


## The middle of the player's line in the first battle their units stand in, and the way
## from it to the foe's. False when there is none.
func __find_lines(ctx: Map3DContext, data: DataRepository, field: GameState) -> bool:
	for battle: Dictionary in field.battles:
		var near: Array[Vector2] = []
		var far: Array[Vector2] = []
		for side: String in BattleSystem.SIDES:
			for code: String in battle[side]:
				var at := ctx.to_world(ArmyRoute.metres_to_pack(data, Units.at_m(data, field, code)))
				if field.regiments.has(code):
					near.append(at)
				else:
					far.append(at)
		if near.is_empty() or far.is_empty():
			continue
		var ours := __mean(near)
		var theirs := __mean(far)
		if ours.is_equal_approx(theirs):
			continue
		__near = ours
		__way = (theirs - ours).normalized()
		return true
	return false


static func __mean(points: Array[Vector2]) -> Vector2:
	var sum := Vector2.ZERO
	for p: Vector2 in points:
		sum += p
	return sum / float(points.size())


