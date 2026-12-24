class_name Map3DHudArmies
extends Map3DHudPiece
## MILITARY on the 3D map's HUD: near, a land unit is its 3D piece (Map3DLayerUnits)
## with nothing drawn over it but, in a battle, its strength bar (Map3DHudStrength); a
## selected one glows on the ground under it (Map3DUnitGlow, in 3D). A unit with no
## piece (a fleet) keeps its flat counter (ArmyCounters). Strategic mode instead
## draws one shared-resource symbol per stack of admitted units (Map3DUnitStacks),
## which a click opens into one card a unit. Each march's road ahead and its end
## ring are drawn here too. Its sizes are edited on the node.

## A fleet counter's height, design px, held between these — it
## reads far out and never swamps the ground close in.
@export var badge_min_px := 18.0
@export var badge_max_px := 30.0
## The dashed road a marching regiment still has ahead, design px wide (in
## the realm's own colour); its end ring is four times it.
@export var route_px := 2.0
## The drag selection box's line, design px; edited on the node.
@export var box_color := Color(1.0, 0.92, 0.6, 0.9)
@export var box_width_px := 1.5
@export var symbols: Map3DUnitSymbols
## A stack of far symbols opened or shut: what glows follows it.
signal stack_toggled

var _drawn := 0
## markers()' cut and the pose it was cut for (see there).
var _cache: Array = []
var _key: Array = []
var _observations_key: Array = []
var _observations: Dictionary = {}
## The symbols' points and what they were made of (__standing).
var __stands: Array[Map3DSymbolPoint] = []
var __stands_key: Array = []
var _symbol_nodes: Dictionary = {}
var _ink_look: Array = []
var _box_ink: Node2D
## Who was stacked with whom in the last cut (code -> its stack's lead), and the
## opened stack: one of its units, and the camera distance it was opened at.
var _stacked: Dictionary = {}
var _open := ""
var _open_m := 0.0
## Each march's road as last drawn, code -> _road_on_screen.
var _roads: Dictionary = {}


func bind(p_ctx: Map3DContext, p_src: Map3DHudSources) -> void:
	super(p_ctx, p_src)
	if ctx != null:  # as the map loads, not in the frame that first shows a counter
		Map3DDeclutter.prepare(ctx.repo.bal("map3d_declutter_step_px"), ctx.repo.bal("map3d_declutter_max_px"))


## A fleet counter's height in design px: map_army_badge_native_px of the map
## at the scale the target is seen at, held between `badge_min_px` and
## `badge_max_px` so it reads far out and never swamps the ground close in.
func badge_height() -> float:
	if ctx == null:
		return 0.0
	var seen := float(ctx.meta.get("m_per_px", 50.0)) / maxf(cam.metres_per_pixel(), 0.0001)
	return clampf(ctx.repo.bal("map_army_badge_native_px") * seen,
		badge_min_px, badge_max_px)


## The counters of the player's units that have NO 3D piece (a fleet) before
## the camera, in design px, kept clear of the settlement marks and the
## pieces. [] while the layer is off.
func markers() -> Array:
	if not bound() or not src.mode.military:
		return []
	if src.mode.symbols:
		_symbol_observations()
		if _open != "" and not is_equal_approx(cam.distance, _open_m): _open = ""  # a change of zoom closes it
		var layout_key := ["map_army_stack_gap_px", "map3d_declutter_step_px", "map3d_unit_stack_nudge_px",
			"map3d_unit_stack_leave", "map3d_unit_symbol_sat", "map3d_unit_symbol_lum"].map(ctx.repo.bal)
		if symbols != null: layout_key.append_array([symbols.marker_size, symbols.card_step, symbols.glyphs.hash()])
		var symbol_key := [cam.camera.global_transform, cam.view_size, cam.viewport_px_scale(), true,
			_observations_key, _open, src.mode.theme, layout_key]
		if symbol_key != _key:
			_cache = _symbol_markers(_observations)
			_key = symbol_key
		return _cache
	# Asked up to three times a frame — the HUD's draw, Map3DPicker.pick_at and
	# Map3DHudLandmarks' clearance — so it is cut once per camera pose: the pose,
	# the view's size, the render scale, the layer's switch, the date, the
	# pieces' moves (they are obstacles) and the selection (placed first).
	var st := src.game.state()
	var key := [cam.camera.global_transform, cam.view_size, cam.viewport_px_scale(),
		src.mode.military, st.tick if st != null else 0, st.day if st != null else 0,
		unit_rects().size(), src.units.moves(), src.selection.lit().duplicate()]
	if key == _key:
		return _cache
	_cache = _cut()
	_key = key
	return _cache


## Admission changes with world state, never with the camera's projection.
func _symbol_observations() -> Dictionary:
	var st := src.game.state()
	var key := [ctx.repo, src.game.dev, ctx.repo.bal("player_sight_km"), ctx.repo.bal("ghost_keep_days"), ctx.repo.army_scouting.hash(), st]
	if st != null:  # worked out once a kernel revision (Map3DGameView.per_revision)
		key.append_array(src.game.per_revision(&"armies", func() -> Array: return [st.absolute_day(), StateRecord.revision_of(st.regiments), StateRecord.revision_of(st.foes),
			st.sightings.hash(), StateRecord.revision_of(st.sightings), st.army_roster.hash(), st.military_rosters.hash(), StateRecord.revision_of(st.military_rosters),
			st.military_cohorts.hash(), st.province_owner.hash(), st.manor_owner.hash(), st.ai_hosts.hash(), StateRecord.revision_of(st.ai_hosts)]))
	if key != _observations_key:
		_observations = {"regiments": src.game.regiments(), "ghosts": src.game.ghosts()}
		_observations_key = key
	return _observations


func _symbol_markers(observations: Dictionary = {}) -> Array:
	if symbols == null: return []
	if observations.is_empty(): observations = _symbol_observations()
	var points: Array[Map3DSymbolPoint] = []
	for point in __standing(observations):
		var at: Variant = cam.project(point.world)
		if at == null: continue
		point.pos = at
		points.append(point)
	# grouped before the view's edge cuts any: a stack does not lose its cards one by one as it pans out
	var cell := symbols.cell(ctx.repo)
	var stacks := Map3DUnitStacks.group(points, _stacked, cell, cell * ctx.repo.bal("map3d_unit_stack_leave"))
	_stacked.clear()
	for stack in stacks:
		for code in stack.codes(): _stacked[code] = stack.lead.code
	var frame := Rect2(Vector2.ZERO, cam.view_size).grow(cell.length())
	stacks = stacks.filter(func(stack: Map3DSymbolStack) -> bool: return frame.has_point(stack.lead.pos))
	var out := symbols.layout(ctx.repo, stacks, _on_land, hud().badges().badges().map(func(b: ManorBadge) -> Rect2: return b.rect))
	return out if _open == "" else _opened(out, stacks)


## Every far symbol's point (Map3DUnitSymbols.point_of, ghost_of) with the ground it stands on,
## `world`: what a camera's move leaves as it was, so it is kept while the admitted units and
## their look are. A cut writes `pos` anew in each, so a point is read within its cut only.
func __standing(observations: Dictionary) -> Array[Map3DSymbolPoint]:
	var key := [_observations_key, symbols, symbols.glyphs.hash(), symbols.ink,
		ctx.repo.bal("map3d_unit_symbol_sat"), ctx.repo.bal("map3d_unit_symbol_lum")]
	if key == __stands_key: return __stands
	var out: Array[Map3DSymbolPoint] = []
	var hues: Dictionary = {}  # realm -> its frames' hue
	for reg: Dictionary in observations["regiments"]:
		var realm := String(reg.get("kingdom_code", ""))
		if not hues.has(realm): hues[realm] = symbols.hue_of(ctx.repo, realm)
		var point := symbols.point_of(ctx.repo, reg, Vector2.ZERO, hues[realm])
		point.world = ctx.ground_of_pack(ArmyRoute.position_of(ctx.repo, src.game.state(), reg))
		out.append(point)
	for ghost: Dictionary in observations["ghosts"]:
		var point := symbols.ghost_of(Sighting.GHOST_CODE + String(ghost["key"]), Vector2.ZERO)
		point.world = ctx.ground_of_pack(ArmyRoute.metres_to_pack(ctx.repo, Vector2i(ghost["x_m"], ghost["y_m"])))
		out.append(point)
	__stands = out
	__stands_key = key
	return out


## Whether a design px of the view lies on land.
func _on_land(pos: Vector2) -> bool:
	var ground: Variant = cam.ground_at(pos)
	return ground != null and (ground as Vector3).y > float(ctx.meta.get("sea_y", 0.0))


## `list` with the opened stack's symbol replaced by its units' own cards, over
## everything else. It closes when the stack is gone or down to one unit.
func _opened(list: Array[Map3DSymbolMarker], stacks: Array[Map3DSymbolStack]) -> Array[Map3DSymbolMarker]:
	for i: int in list.size():
		var closed := list[i]
		if not closed.codes.has(_open): continue
		if closed.codes.size() < 2: break
		var stack: Map3DSymbolStack = stacks.filter(func(s: Map3DSymbolStack) -> bool: return s.lead.code == _stacked[_open])[0]
		var members := stack.members
		var places := Map3DUnitStacks.fan(members.size(), symbols.marker_size + Vector2.ONE * ctx.repo.bal("map_army_stack_gap_px"))
		list.remove_at(i)
		for k: int in members.size(): list.append(symbols.marker(Map3DSymbolStack.new(members[k]), closed.anchor, places[k]))
		return list
	_open = ""
	return list


## A click on `picked`: true when it was a closed stack, which opens instead of
## being chosen. A click on anything but a card of the open stack closes that one.
func opens_stack(picked: MapTarget) -> bool:
	var code := picked.code if picked != null else ""
	var closed := picked != null and picked.kind == MapTarget.Kind.STACK
	var was := _open
	if closed:
		_open = code
		_open_m = cam.distance
	elif _open != "" and (picked == null or picked.kind != MapTarget.Kind.REGIMENT or _stacked.get(code, "") != _stacked.get(_open, "")):
		_open = ""
	if _open != was: stack_toggled.emit()
	return closed


func _cut() -> Array:
	var repo := ctx.repo
	var camera := cam.camera
	var s := cam.viewport_px_scale()
	var h := badge_height()
	var frame := Rect2(Vector2.ZERO, cam.view_size).grow(h * 4.0)
	var points: Array = []
	for r: Dictionary in src.game.regiments():
		if src.units.has_piece(String(r["regiment_code"])):
			continue  # the piece is the unit: nothing over it
		var ground := ctx.pack_ground(ArmyRoute.position_of(repo, src.game.state(), r))
		if camera.is_position_behind(ground):
			continue
		var sp := camera.unproject_position(ground) / s
		if frame.has_point(sp):
			var pt := {"reg": r, "pos": sp, "text": str(Sighting.men_of(repo, src.game.state(), String(r["regiment_code"])))}
			if src.game.fogged(String(r["regiment_code"])):
				# an enemy unit the crown sees: its men as the seers' estimate (Sighting)
				pt["text"] = "≈" + Intel.num(Sighting.about(repo, Sighting.men_of(repo, src.game.state(),
					String(r["regiment_code"])), int(repo.bal("player_sight_estimate_quality")), 0))
			points.append(pt)
	if points.is_empty():
		return []
	var keep_off: Array = cam.settlement_rects()
	keep_off.append_array(unit_rects().values())
	# the names: the kingdoms' and the capital's (a fleet in
	# port keeps off both)
	var labels := sibling("Labels") as Map3DHudLabels
	if labels != null:
		keep_off.append_array(labels.rects())
	return ArmyCounters.layout(repo, points, h, keep_off, src.selection.lit())


func drawn_count() -> int:
	return _drawn


## Each regiment's click box on screen, design px: its piece's near, its symbol's far.
func unit_rects() -> Dictionary: return hit_rects(src.units.screen_rects()) if src != null else {}


func hit_rects(near_rects: Dictionary) -> Dictionary:
	if not bound() or not src.mode.military: return {}
	if not src.mode.symbols: return near_rects
	var rects: Dictionary = {}
	for marker: Map3DSymbolMarker in markers():
		for code: String in marker.codes: rects[code] = marker.rect
	return rects


func _draw() -> void:
	if not bound():
		clear_symbols()
		return
	var list := markers()
	_drawn = list.size()
	if src.mode.military: _draw_routes(_observations["regiments"] if src.mode.symbols else src.game.regiments())
	if src.mode.symbols and symbols != null:
		for marker: Map3DSymbolMarker in list:  # a card or a stack off its true place: a thin line back to it, under the symbols
			var centre := marker.symbol_rect.get_center()
			if not centre.is_equal_approx(marker.anchor): draw_line(marker.anchor, centre, marker.ink, symbols.line_px, true)
		_sync_symbol_nodes(list)
		if src.selection.box_rect.has_area() and _box_ink == null:
			_box_ink = Node2D.new()
			_box_ink.z_index = 1
			add_child(_box_ink)
			_box_ink.draw.connect(func() -> void: _box_ink.draw_rect(src.selection.box_rect, box_color, false, box_width_px))
		if _box_ink != null:
			_box_ink.visible = src.selection.box_rect.has_area()
			_box_ink.queue_redraw()
	else:
		clear_symbols()
		ArmyCounters.draw(self, ctx.repo, list, src.selection.lit())
		if src.selection.box_rect.has_area(): draw_rect(src.selection.box_rect, box_color, false, box_width_px)


func clear_symbols() -> void:
	_open = ""
	_stacked.clear()
	_sync_symbol_nodes([])
	if _box_ink != null: _box_ink.hide()


## Keep ink commands until their appearance changes; a pan only moves each item.
func _sync_symbol_nodes(list: Array) -> void:
	if list.is_empty() and _symbol_nodes.is_empty(): return
	var look := [symbols, symbols.glyphs.hash(), symbols.frames.hash(), symbols.marker_size,
		symbols.line_px, symbols.frame_px, symbols.card_step, symbols.dash_px, symbols.ink, symbols.paper, symbols.selected_ink,
		symbols.font, symbols.font_px] if symbols != null else []
	var changed := look != _ink_look
	_ink_look = look
	var keep: Dictionary = {}
	var order := 0
	var lit := src.selection.lit()
	for marker: Map3DSymbolMarker in list:
		var code := marker.code
		keep[code] = true
		if not _symbol_nodes.has(code):
			var ink_node := Node2D.new()
			add_child(ink_node)
			ink_node.draw.connect(func() -> void:
				var look_key: Array = ink_node.get_meta("look")
				symbols.draw_symbol(ink_node, Rect2(-symbols.marker_size * 0.5, symbols.marker_size), look_key[0], look_key[1],
					look_key[2], look_key[3], look_key[4], look_key[5]))
			_symbol_nodes[code] = ink_node
		var ink: Node2D = _symbol_nodes[code]
		ink.position = marker.symbol_rect.get_center()
		if ink.get_index() != order: move_child(ink, order)
		order += 1
		var key := [marker.arm, marker.frame, marker.royal, marker.codes.any(lit.has), marker.ink, marker.cards]
		if changed or ink.get_meta("look", []) != key:
			ink.set_meta("look", key)
			ink.queue_redraw()
	for code: String in _symbol_nodes.keys():
		if not keep.has(code):
			(_symbol_nodes[code] as Node2D).hide()
			(_symbol_nodes[code] as Node2D).queue_free()
			_symbol_nodes.erase(code)


## Each marching regiment's road still ahead: a dashed line DRAPED on the
## ground from where its piece is DRAWN along its route to where it was sent, and a ring
## there, in the realm's own colour as its aim was — the order made visible,
## so a click that sent a column is seen to have. Draped, not a straight line
## between two projected ends: the column walks the ground's rises and falls,
## and at the camera's tilt a chord over a hill would leave the piece walking off its
## own road.
func _draw_routes(regiments: Array) -> void:
	if not src.mode.military:
		return
	var repo := ctx.repo
	var st := src.game.state()
	if st == null:
		return
	var s := cam.viewport_px_scale()
	var w := route_px
	var shown: Dictionary = {}
	var origins_ready := false
	var kept: Dictionary = {}
	for r: Dictionary in regiments:
		var code := String(r["regiment_code"])
		if src.game.fogged(code) or ArmyRoute.order_of(repo, st, code) != ArmySystem.ORDER_MARCH:
			continue  # an enemy's road ahead is not the crown's to see
		if not origins_ready:
			shown = src.units.drawn_positions()
			origins_ready = true
		# along its route still ahead, the curve it walks
		var route := ArmyRoute.route_px(repo, st, code)
		if route.is_empty():
			continue
		kept[code] = _road_on_screen(code, route)
		var pts := draped(shown.get(code, ctx.to_world(ArmyRoute.position_of(repo, st, r))), ctx.to_world(route[0]))
		var rest: PackedVector2Array = kept[code][1]
		pts.append_array(rest if pts.is_empty() else rest.slice(1))
		if pts.size() < 2:
			continue
		var ink := MapPalette.color_of(repo, String(r.get("kingdom_code", "")))
		MapRuler.dashed_path(self, pts, ink, w, w * 4.0, Rect2(Vector2.ZERO, cam.view_size))
		var to: Variant = _screen_of(ArmyRoute.destination_of(repo, st, code))
		if to != null:
			draw_arc((to as Vector2) / s, w * 4.0, 0.0, TAU, 24, ink, w, true)
	_roads = kept


## A march's road from its next point on, draped on the ground: [what it was cut for, design px].
## It is cut again when the camera or the road moves; the stretch before it moves with the piece.
func _road_on_screen(code: String, route: PackedVector2Array) -> Array:
	var key := [cam.camera.global_transform, cam.view_size, cam.viewport_px_scale(), route]
	if _roads.has(code) and _roads[code][0] == key:
		return _roads[code]
	var pts := PackedVector2Array()
	for i: int in range(1, route.size()):
		var leg := draped(ctx.to_world(route[i - 1]), ctx.to_world(route[i]))
		pts.append_array(leg if pts.is_empty() else leg.slice(1))
	return [key, pts]


## Every committed march's end ring, an ArmyMark (code, pos) in design px — what a click
## on it hits (Map3DPicker: the route menu).
func route_ends() -> Array:
	var out: Array = []
	var st := src.game.state() if bound() else null
	if st == null or not src.mode.military:
		return out
	var s := cam.viewport_px_scale()
	for r: Dictionary in src.game.regiments():
		var code := String(r["regiment_code"])
		if src.game.fogged(code) or ArmyRoute.order_of(ctx.repo, st, code) != ArmySystem.ORDER_MARCH:
			continue
		var to: Variant = _screen_of(ArmyRoute.destination_of(ctx.repo, st, code))
		if to != null:
			var end := ArmyMark.new()
			end.code = code
			end.pos = (to as Vector2) / s
			out.append(end)
	return out


func _screen_of(pack: Vector2) -> Variant:
	var xz := Map3DGeometry.pack_to_world(ctx.meta, pack)
	var p := Vector3(xz.x, ctx.height_at(xz), xz.y)
	if cam.camera.is_position_behind(p):
		return null
	return cam.camera.unproject_position(p)
