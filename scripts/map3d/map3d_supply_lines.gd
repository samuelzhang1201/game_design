class_name Map3DSupplyLines
extends RefCounted
## The supply lines on the 3D map (spec 2026-10-07-army-supply-lines §5.3;
## 实心的金色线，带流动感，实时跟随军队移动): one solid gold
## ribbon per FLOWING line, flowing from its town to the column along the
## road, its end following the piece where Map3DLayerUnits draws it every
## frame (a body and a tail, Map3DSupplyRoad); an ordered, riding or
## cut line is not drawn (the card and the missives say why), a FRONT one is
## Map3DSupplyBroken's dark dashed road, and none while
## the regiments are hidden. While a supply point is picked (the aim's
## supply_towns, burg -> Msg.ok() lit or the reason it is greyed), a ring round each
## realm town at its reach — the ground a click names it by (ArmyTerrain.town_at)
## — and the chosen town's road dashed (supply_road, pack px). Looks:
## scenes/map3d/materials/lines/supply_*.tres. Never the session.

var ctx: Map3DContext
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var lines: Map3DLayerLines
## The order being aimed: its supply pick (towns and road) is drawn here.
var aim: Map3DAim
## The drawn pieces (shown_positions); null draws the lines to the kernel's spot.
var units: Map3DLayerUnits
## How many times the flowing lines were laid (a test seam).
var draws := 0
## code -> hash(day, its line record): the road below was searched for it.
var _line_sigs: Dictionary = {}
## code -> the flowing line's road in world XZ, searched once a day a line.
var _roads: Dictionary = {}
var _shown_on := true
## Seconds since the bodies were last laid (map3d_supply_follow_s).
var _since := 0.0
## code -> [cut, arc]: the body runs over the road's points before `cut`, `arc` metres long.
var _cut: Dictionary = {}
## Where the pieces were when the bodies, and the tails, were last laid.
var _body_sig := 0
var _tail_sig := 0
## The FRONT lines' dark dashed roads.
var broken := Map3DSupplyBroken.new()


func bind(p_ctx: Map3DContext, p_game: Map3DGameView, p_lines: Map3DLayerLines, p_aim: Map3DAim, p_units: Map3DLayerUnits,
		p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	game = p_game
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	lines = p_lines
	aim = p_aim
	units = p_units
	broken.bind(p_ctx, game, p_lines, p_units, qual)
	_line_sigs.clear()
	_roads.clear()
	_cut.clear()


## A road (pack px) in world XZ, laid on the drawn roads, a point every line
## step. The courier's road leaves the roads in straight grid legs; they are
## rounded (as the roads are drawn, map_route_smoothing_steps) before the
## points near a road are put back on it, so an off-road leg reads as a track;
## the out-and-back spurs are cut before and after, the steps where the snap
## starts or stops eased (map3d_supply_ease_passes) so no join kinks, and the
## turns from one road onto another rounded (map3d_supply_corner_steps).
static func world(p_ctx: Map3DContext, route: PackedVector2Array, step: float) -> PackedVector2Array:
	var step_px := step / maxf(float(p_ctx.meta.get("m_per_px", 1.0)), 0.001)
	var round := MapGeometry.smooth_open(route, int(p_ctx.repo.bal("map_route_smoothing_steps")))
	var laid := Map3DSupplyRoad.on_roads(p_ctx.repo,
		Map3DSupplyRoad.unspur(Map3DGeometry.resample(round, step_px), step_px))
	laid = Map3DSupplyRoad.soften(Map3DSupplyRoad.unspur(laid, step_px),
		int(p_ctx.repo.bal("map3d_supply_ease_passes")))
	laid = Map3DSupplyRoad.round_corners(laid, int(p_ctx.repo.bal("map3d_supply_corner_steps")),
		p_ctx.repo.bal("map3d_supply_corner_turn_deg"))
	var pts := PackedVector2Array()
	for p in laid:
		pts.append(p_ctx.to_world(p))
	return pts


## Every FLOWING line's road in world XZ, {code: points}, the town first.
static func roads_world(p_ctx: Map3DContext, game: Map3DGameView, step: float) -> Dictionary:
	var out := {}
	var st := game.state()
	if st == null:
		return out
	for code: String in _flowing(st):
		var road := road_of(p_ctx, st, code, step)
		if road.size() >= 2:
			out[code] = road
	return out


## The regiments whose line is FLOWING, code order.
static func _flowing(st: GameState) -> Array:
	var out: Array = []
	for c in st.supply_lines.keys():
		if String((st.supply_lines[c] as Dictionary).get("state", "")) == SupplyLines.FLOWING:
			out.append(String(c))
	out.sort()
	return out


## One line's road in world XZ (its route searched now), or empty.
static func road_of(p_ctx: Map3DContext, st: GameState, code: String, step: float) -> PackedVector2Array:
	var route := SupplySystem.route_px(p_ctx.repo, st, code)
	return world(p_ctx, route, step) if route.size() >= 2 else PackedVector2Array()


## Every FLOWING line's road in world XZ, code order; with `shown` ({code:
## world XZ}, where the pieces are drawn) each ends at its piece.
static func lines_world(p_ctx: Map3DContext, game: Map3DGameView, step: float, shown: Dictionary = {}) -> Array:
	var roads := roads_world(p_ctx, game, step)
	var out: Array = []
	for code: String in roads:
		out.append(to_piece(p_ctx, game, code, roads[code], shown))
	return out


## `road` to where its regiment's piece is drawn — only within the distance a
## drawn piece may stand from the kernel's spot (Map3DUnits.snap_m), so a
## piece no longer walking (quartered, gone) leaves the road as it was.
static func to_piece(p_ctx: Map3DContext, game: Map3DGameView, code: String, road: PackedVector2Array, shown: Dictionary) -> PackedVector2Array:
	if not shown.has(code) or road.is_empty():
		return road
	var piece: Vector2 = shown[code]
	if piece.distance_to(road[road.size() - 1]) > Map3DUnits.snap_m(p_ctx.repo, game.state(), code, p_ctx.meta):
		return road
	return Map3DSupplyRoad.follow(road, piece)


static func _ring(p_ctx: Map3DContext, burg: Dictionary, step: float) -> PackedVector2Array:
	var c := Vector2(float(burg["x"]), float(burg["y"]))
	var r := ArmyTerrain.town_reach_px(p_ctx.repo, burg)
	var pts := PackedVector2Array()
	for i in 49:
		var a := TAU * float(i) / 48.0
		pts.append(p_ctx.to_world(c + Vector2(cos(a), sin(a)) * r))
	return Map3DGeometry.resample(pts, step)


func _shown() -> Dictionary:
	return units.shown_positions() if units != null else {}


## Where `code`'s piece is drawn while it walks its line's road (within
## Map3DUnits.snap_m of the road's end, as to_piece); null else.
func _piece(code: String, shown: Dictionary) -> Variant:
	var road: PackedVector2Array = _roads.get(code, PackedVector2Array())
	if not shown.has(code) or road.size() < 2:
		return null
	var at: Vector2 = shown[code]
	if at.distance_to(road[road.size() - 1]) <= Map3DUnits.snap_m(ctx.repo, game.state(), code, ctx.meta):
		return at
	return null


## Lay the bodies — each road up to its cut by its drawn piece, or whole —
## from the roads in hand, then the tails.
func _draw_lines() -> void:
	draws += 1
	var shown := _shown()
	var out: Array = []
	_cut.clear()
	if units == null or units.shown:
		var codes: Array = _roads.keys()
		codes.sort()
		for code: String in codes:
			var road: PackedVector2Array = _roads[code]
			var piece: Variant = _piece(code, shown)
			if piece == null:
				out.append(road)
				continue
			var body := road.slice(0, int(Map3DSupplyRoad.nearest(road, piece)[0]))
			_cut[code] = [body.size(), Map3DSupplyRoad.arc(body)]
			out.append(body)
	lines.set_lines("SupplyLines", out, Map3DLayerLines.SUPPLY_LINE, Map3DPriority.SUPPLY_LINES)
	_body_sig = _pieces_sig()
	_draw_tails()


## Each tail from its body's cut to its piece, UV carried on from the body;
## false (nothing laid) when a piece came onto or left its road.
func _draw_tails() -> bool:
	var shown := _shown()
	var tails: Array = []
	var offsets: Array = []
	var codes: Array = _roads.keys()
	codes.sort()
	for code: String in codes:
		var road: PackedVector2Array = _roads[code]
		var piece: Variant = _piece(code, shown)
		if (piece == null) != (not _cut.has(code)):
			return false  # a piece came onto, or left, its road: the bodies again
		if piece == null:
			continue
		var cut := int(_cut[code][0])
		var at := Map3DSupplyRoad.nearest(road, piece)
		# nearer a stretch before the cut (walked back, or off the road's
		# end): straight from the cut until the body is laid again
		tails.append(Map3DSupplyRoad.tail(road, cut, piece, at) if int(at[0]) >= cut
			else PackedVector2Array([road[cut - 1], piece]))
		offsets.append(float(_cut[code][1]))
	_tail_sig = _pieces_sig()
	lines.put_look("SupplyTails", Map3DSupplyRoad.tail_arrays(tails, offsets, ctx.height_at),
		Map3DLayerLines.SUPPLY_LINE, Map3DPriority.SUPPLY_LINES)
	return true


## Search again each FLOWING line whose day or record moved since its road
## was searched; forget the lines no longer flowing. True when any changed.
func _refresh_roads(st: GameState) -> bool:
	var day := st.absolute_day()
	var live := {}
	var changed := false
	for code: String in _flowing(st):
		live[code] = true
		var sig := hash([day, (st.supply_lines[code] as Dictionary).hash()])
		if _line_sigs.get(code, 0) == sig:
			continue
		_line_sigs[code] = sig
		changed = true
		var road := road_of(ctx, st, code, qual.line_step())
		if road.size() >= 2:
			_roads[code] = road
		else:
			_roads.erase(code)
	for code: String in _line_sigs.keys():
		if not live.has(code):
			_line_sigs.erase(code)
			_roads.erase(code)
			changed = true
	return changed


## The lines again, every road searched anew, and the pick.
func redraw() -> void:
	if ctx == null or lines == null:
		return
	_line_sigs.clear()
	_roads.clear()
	var st := game.state()
	if st != null:
		_refresh_roads(st)
	_draw_lines()
	broken.redraw()
	redraw_pick()


## The pick's rings and its preview only (the aim's supply_changed): no
## line's road is searched.
func redraw_pick() -> void:
	if ctx == null or lines == null:
		return
	var pick: Dictionary = aim.supply_towns if aim != null else {}
	var lit: Array = []
	var off: Array = []
	var towns: Array = pick.keys()
	towns.sort()
	for t: String in towns:
		if ctx.repo.burgs.has(t):
			(lit if Msg.is_ok(pick[t]) else off).append(_ring(ctx, ctx.repo.burgs[t], qual.line_step()))
	lines.set_lines("SupplyPick", lit, Map3DLayerLines.SUPPLY_PICK, Map3DPriority.SELECTION)
	lines.set_lines("SupplyPickOff", off, Map3DLayerLines.SUPPLY_PICK_OFF, Map3DPriority.SELECTION)
	var preview: PackedVector2Array = aim.supply_road if aim != null else PackedVector2Array()
	lines.set_lines("SupplyPreview", [world(ctx, preview, qual.line_step())] if preview.size() >= 2 else [],
		Map3DLayerLines.SUPPLY_PREVIEW, Map3DPriority.SELECTION)


## Per frame. A line's road is searched once a day (or when its record
## moves) and the lines laid at once; a piece walking with a line re-lays its
## short tail every frame it moved, and the bodies from the roads in hand — no
## search — at most once every map3d_supply_follow_s (at once when a piece
## comes onto or leaves its road); hiding or showing the regiments, at once.
func step(delta: float) -> void:
	var st := game.state() if ctx != null else null
	if st == null or lines == null:
		return
	_since += delta
	broken.step(delta)
	var fresh := _refresh_roads(st)
	var on := units == null or units.shown
	var moved := _pieces_sig()
	if fresh or on != _shown_on or (moved != _body_sig and _since >= ctx.repo.bal("map3d_supply_follow_s")):
		_shown_on = on
		_since = 0.0
		_draw_lines()
	elif moved != _tail_sig and not _draw_tails():
		_since = 0.0
		_draw_lines()


## Where the pieces with a line are drawn.
func _pieces_sig() -> int:
	var shown := _shown()
	var at: Array = []
	for code: String in _roads:
		at.append(shown.get(code, Vector2.ZERO))
	return hash(at)
