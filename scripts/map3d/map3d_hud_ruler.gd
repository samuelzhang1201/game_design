class_name Map3DHudRuler
extends Map3DHudPiece
## The MARCH aim's ruler on the 3D map's HUD, over the scale bar: draped on
## the ground, the reading the HORIZONTAL ground distance in the pack's own
## measure (map_units_per_metre); ticks on the 1-2-5 step at the target's
## scale.

## The points a unit's place is drawn round with.
const RING_POINTS := 32
## A march of several, each unit's way and place: the line's width in design px, how strongly the way
## and the ground of the place are tinted with the realm's colour. Edited on the node.
@export var way_px := 1.5
@export_range(0.0, 1.0) var way_opacity := 0.55
@export_range(0.0, 1.0) var place_opacity := 0.22

var _eta_key := ""
var _eta := 0


## The aim follows the pointer, so it redraws every frame while one is up.
func _process(_delta: float) -> void:
	if bound() and src.aim.code != "":
		queue_redraw()


## Days for a courier sent now to reach the column: one Dijkstra per aim, not
## per frame — the route depends only on where the column stands, and the
## weather only on the day.
func _courier_eta(code: String) -> int:
	var st := src.game.state()
	var reg := Units.row(ctx.repo, code, src.game.state())
	if st == null or reg.is_empty() or not CourierSystem.carries_orders(reg):
		return 0
	var key := "%s|%s|%d" % [code, ArmyRoute.position_of(ctx.repo, st, reg), st.absolute_day()]
	if key != _eta_key:
		_eta_key = key
		_eta = CourierSystem.eta_days(ctx.repo, st, CourierSystem.ORDINARY, code)
	return _eta


func _draw() -> void:
	if not bound():
		return
	_draw_aim()


## A MARCH being aimed: the measuring ruler from the regiment's piece to the
## ground under the pointer, in the player's own realm colour and ending in an
## arrowhead, reading the distance and the days it will take, walked over the
## ground and the weather on the way (ArmyRoute.march_days_between) — the
## card's "days out" figure. Through its waypoints it runs along the CURVE the
## column will walk (ArmyRoute.curve_px), each waypoint a small ring to grab
## (Map3DRouteEdit), and measures along it.
func _draw_aim() -> void:
	var code: String = src.aim.code
	if code == "":
		return
	# To the pointer while aiming; to the clicked destination while its
	# confirm is asked.
	var hit: Variant = cam.ground_at(get_local_mouse_position())
	if src.aim.dest.x >= 0.0:
		hit = ctx.ground_of_pack(src.aim.dest)
	if hit == null:
		return
	_draw_places()
	var repo := ctx.repo
	var reg := Units.row(repo, code, src.game.state())
	var b3 := hit as Vector3
	var to_px := ArmyRoute.march_end(repo, reg, ctx.to_pack(Vector2(b3.x, b3.z)))
	var pts := Map3DRouteEdit.control_points(src.aim, ctx, src.game, src.units, to_px)
	var from: Vector2 = pts[0]
	var wps := src.aim.waypoints
	# from where the piece is DRAWN, along the ground it will walk
	var world: Array = []
	for p: Vector2 in ArmyRoute.curve_px(repo, from, Array(wps), to_px, String(reg.get("is_naval", "0")) == "1"):
		world.append(ctx.to_world(p))
	var path := PackedVector2Array()
	for i in range(1, world.size()):
		var leg := draped(world[i - 1], world[i])
		path.append_array(leg if path.is_empty() else leg.slice(1))
	if path.size() < 2:
		return
	var k := Map3DGeometry.map_units_per_metre(ctx.repo.map_info, ctx.meta)
	var total := 0.0
	for i in range(1, world.size()):
		total += (world[i - 1] as Vector2).distance_to(world[i])
	total *= k
	var step := MapRuler.tick_step(cam.metres_per_pixel() * k, repo.bal("map_ruler_tick_min_px"))
	var ticks := PackedVector2Array()
	if total > 0.0:
		for d in MapRuler.ticks(total, step):
			var t: Variant = on_ground(_along(world, d / k))
			if t != null:
				ticks.append(t)
	# ONE arrival day: the courier's ride, then the march over the ground and
	# the weather it will meet
	var days := 0
	var st := src.game.state()
	if st != null and ArmyRoute.day_march_m(repo, st, code) > 0:
		var ride := _courier_eta(code)
		days = ride + ArmyRoute.march_days_between(repo, st, code,
			ArmyRoute.position_of(repo, st, reg), to_px, st.absolute_day() + ride, Array(wps))
	var text := MapRuler.reading(total, Map3DGeometry.map_unit(ctx.repo.map_info, ctx.meta))
	if days > 0:
		text += " · " + Words.say(repo, null, "words.days", {"n": days})
	var ink := MapPalette.color_of(repo, String(reg.get("kingdom_code", "")))
	MapRuler.draw(self, repo, path[0], path[path.size() - 1], ticks, text, 1.0, ink, true, path)
	var r := repo.bal("map3d_route_handle_px")
	for w: Vector2 in wps:
		var at: Variant = on_ground(ctx.to_world(w))
		if at != null:
			draw_circle(at, r, Color(ink, 0.35))
			draw_arc(at, r, 0.0, TAU, 20, ink, 2.0, true)


## Where each unit of a march of several will stand (Map3DAim.places): the ground its block takes, and
## the way it walks there. The ruler runs to the point they were sent to.
func _draw_places() -> void:
	for code: String in src.aim.places:
		var reg := Units.row(ctx.repo, code, src.game.state())
		var ink := MapPalette.color_of(ctx.repo, String(reg.get("kingdom_code", "")))
		var place := src.aim.places[code]
		_draw_way(code, place, Color(ink, way_opacity))
		var reach := float(ArmyGround.unit_radius(ctx.repo, reg)) / float(ArmyRoute.metres_per_pack_px(ctx.repo))
		var ring := PackedVector2Array()
		for i: int in RING_POINTS:
			var at: Variant = on_ground(ctx.to_world(place + Vector2.from_angle(TAU * float(i) / float(RING_POINTS)) * reach))
			if at == null:
				break
			ring.append(at)
		if ring.size() == RING_POINTS:
			draw_colored_polygon(ring, Color(ink, place_opacity))
			ring.append(ring[0])
			draw_polyline(ring, ink, way_px, true)


func _draw_way(code: String, place: Vector2, ink: Color) -> void:
	var points := Map3DRouteEdit.way_points(code, Array(src.aim.waypoints), place, ctx, src.game, src.units)
	var road := ArmyRoute.curve_px(ctx.repo, points[0], points.slice(1, -1), place)
	var way := PackedVector2Array()
	for i: int in range(1, road.size()):
		var leg := draped(ctx.to_world(road[i - 1]), ctx.to_world(road[i]))
		way.append_array(leg if way.is_empty() else leg.slice(1))
	if way.size() > 1:
		draw_polyline(way, ink, way_px, true)


## The world XZ point `d` world metres along the polyline `world`.
static func _along(world: Array, d: float) -> Vector2:
	var left := d
	for i in range(1, world.size()):
		var a: Vector2 = world[i - 1]
		var b: Vector2 = world[i]
		var seg := a.distance_to(b)
		if left <= seg and seg > 0.0:
			return a.lerp(b, left / seg)
		left -= seg
	return world[world.size() - 1]
