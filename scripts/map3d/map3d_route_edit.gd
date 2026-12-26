class_name Map3DRouteEdit
extends RefCounted
## Bending a planned march on the 3D map. While the march's confirm stands
## (`aim.dest` held) a left press within map3d_route_grab_px of a waypoint
## takes it, of the line inserts a waypoint there on the leg it lies on;
## dragging moves it over the ground and the release hands the waypoints on
## (`bent`, the view's `route_bent` for ArmyOrderMenu), which keeps or
## refuses them. The line is the curve the column will walk
## (ArmyRoute.curve_px), from where its piece is drawn.

## The release: the bent waypoints, pack px.
signal bent(waypoints: PackedVector2Array)

## The aimed march (Map3DOrderView.aim) and the pieces it starts from.
var aim: Map3DAim
var units: Map3DLayerUnits
## The game the march starts from (where the kernel has the regiment).
var game: Map3DGameView
var rig: Map3DCameraRig
var ctx: Map3DContext:
	get: return rig.ctx if rig != null else null
## The camera the line is projected through: the rig's, which writes its pose.
var cam: Map3DCameraView:
	get: return rig.cam if rig != null else null
var _index := -1


func bind(p_aim: Map3DAim, p_units: Map3DLayerUnits, p_rig: Map3DCameraRig, p_game: Map3DGameView) -> void:
	aim = p_aim
	game = p_game
	units = p_units
	rig = p_rig


## The planned route's control points, pack px: the piece as drawn, the
## waypoints, the end — `to` (the pointer while aiming) when given.
static func control_points(a: Map3DAim, c: Map3DContext, game: Map3DGameView, u: Map3DLayerUnits, to := Vector2(-1, -1)) -> Array:
	return way_points(a.code, Array(a.waypoints), to if to.x >= 0.0 else a.dest, c, game, u)


## A unit's way through `waypoints` to `end`, pack px, from its piece as drawn.
static func way_points(code: String, waypoints: Array, end: Vector2, c: Map3DContext, game: Map3DGameView, u: Map3DLayerUnits) -> Array:
	var st := game.state()
	var from := ArmyRoute.position_of(c.repo, st, Units.row(c.repo, code, st))
	var shown: Dictionary = u.drawn_positions()
	if shown.has(code):
		from = c.to_pack(shown[code])
	var out: Array = [from]
	out.append_array(waypoints)
	out.append(end)
	return out


## True while a waypoint is in hand.
func bending() -> bool:
	return _index >= 0


## A left press at `pos` (design px): true when it took a waypoint.
func press(pos: Vector2) -> bool:
	if aim == null or ctx == null or aim.code == "" or aim.dest.x < 0.0 or cam.camera == null:
		return false
	var grab := ctx.repo.bal("map3d_route_grab_px")
	var wps := aim.waypoints
	for i in wps.size():
		var at: Variant = screen_of(wps[i])
		if at != null and (at as Vector2).distance_to(pos) <= grab:
			_index = i
			return true
	var leg := _leg_near(pos, grab)
	var hit: Variant = cam.ground_at(pos)
	if leg < 0 or hit == null:
		return false
	var p := ctx.to_pack(Vector2((hit as Vector3).x, (hit as Vector3).z))
	wps.insert(leg, p)
	aim.waypoints = wps
	_index = leg
	return true


## The pointer moved with the waypoint in hand: it follows over the ground.
func drag(pos: Vector2) -> void:
	if _index < 0:
		return
	var hit: Variant = cam.ground_at(pos)
	if hit == null:
		return
	var wps := aim.waypoints
	if _index < wps.size():
		wps[_index] = ctx.to_pack(Vector2((hit as Vector3).x, (hit as Vector3).z))
		aim.waypoints = wps


## Let go: the route goes to the order menu to be checked.
func release() -> void:
	if _index < 0:
		return
	_index = -1
	bent.emit(aim.waypoints)


## The leg of the drawn curve within `grab` px of `pos`, nearest first; -1 for none.
func _leg_near(pos: Vector2, grab: float) -> int:
	var repo := ctx.repo
	var pts_m: Array = []
	for p: Vector2 in control_points(aim, ctx, game, units):
		pts_m.append(MapCoords.pack_to_metres(repo, p))
	var legs := MarchRoute.legs(pts_m, int(repo.bal("army_route_sample_m")))
	var best := -1
	var best_d := grab
	for i in legs.size():
		var prev: Variant = screen_of(MapCoords.metres_to_pack(repo, pts_m[i]))
		for q: Vector2i in legs[i]:
			var at: Variant = screen_of(MapCoords.metres_to_pack(repo, q))
			if prev != null and at != null:
				var d := Geometry2D.get_closest_point_to_segment(pos, prev, at).distance_to(pos)
				if d <= best_d:
					best_d = d
					best = i
			prev = at
	return best


## A pack point on the ground, projected into design px; null behind the camera.
func screen_of(pack: Vector2) -> Variant:
	var p := ctx.ground_of_pack(pack)
	if cam.camera.is_position_behind(p):
		return null
	return cam.camera.unproject_position(p) / cam.viewport_px_scale()
