class_name Map3DSelection
extends RefCounted
## What the player clicked on the 3D map (spec 2026-09-20 §1): a settlement
## (its gold ring), a province or — under MANORS — a manor (its gold outline),
## a regiment or a landmark, and the signals the 2D map sends for each. The
## view re-emits them under its own names, so the screens change nothing.

signal object_selected(entry: Dictionary)
signal province_selected(province_code: String)

var ctx: Map3DContext
var lines: Map3DLayerLines
var markers: Map3DLayerSettlements
var view: Map3DView
var province := ""
var burg := ""
## The manor cell clicked under a theme, -1 for none.
var manor := -1
var king := false
var army := ""
## The units selected together (spec §5.6); [army] after a plain click.
var armies: Array = []


func bind(p_ctx: Map3DContext, p_lines: Map3DLayerLines, p_markers: Map3DLayerSettlements,
		p_view: Map3DView) -> void:
	ctx = p_ctx
	lines = p_lines
	markers = p_markers
	view = p_view


## A left click. On one of the player's regiments it selects him AND opens
## his orders (左键点击兵人，会出现行动清单 — GARRISON, or
## MARCH, which is then aimed with a ruler and confirmed by the next left
## click); on a stack of far symbols it opens the stack and the selection stays;
## anywhere else it selects what it hit. `pos` is design px.
func click(picked: Dictionary, pos: Vector2) -> void:
	if view.opens_stack(picked): return
	if String(picked.get("kind", "")) == "route":
		view.route_clicked.emit(String(picked["code"]), pos)
		return
	select(picked)
	if String(picked.get("kind", "")) == "army":
		view.army_menu_requested.emit(String(picked["code"]), pos)
	elif String(picked.get("kind", "")) == "king":
		view.king_menu_requested.emit(pos)


## The click: a settlement opens its card, land names its province (its
## manor under a theme), the sea clears — exactly the signals WorldMapView
## sends.
func select(picked: Dictionary) -> void:
	if picked.is_empty():
		clear()
		return
	king = String(picked.get("kind", "")) == "king"
	view.select_king(king)
	match String(picked.get("kind", "")):
		"king":
			army = ""
			armies = []
			burg = ""
			_show_ring("")
			_set_province("")
			_refresh_hud()
			object_selected.emit(view.king_entry())
		"burg":
			var code := String(picked["code"])
			army = ""
			armies = []
			_set_province("")
			burg = code
			_show_ring(code)
			object_selected.emit({"title": String(ctx.repo.burgs[code].get("label", code)),
				"obj": {"kind": "burg", "code": code}})
		"province":
			burg = ""
			army = ""
			armies = []
			_show_ring("")
			_set_province(String(picked["code"]))
			province_selected.emit(province)
		"army":
			var code := String(picked["code"])
			burg = ""
			_show_ring("")
			_set_province("")
			army = code
			armies = group_with(code)
			_refresh_hud()
			object_selected.emit({"title": MapObjects.label_of(ctx.repo, picked),
				"obj": {"kind": "army", "code": code, "codes": armies.duplicate()}})
		"manor":
			var cell := int(picked["cell"])
			army = ""
			armies = []
			burg = ""
			_show_ring("")
			province = ""
			manor = cell
			redraw()
			object_selected.emit({"title": MapManors.label_of(ctx.repo, cell),
				"obj": {"kind": "manor", "cell": cell}})
		"courier":
			var id := int(picked["id"])
			burg = ""
			army = ""
			armies = []
			_show_ring("")
			_set_province("")
			_refresh_hud()
			object_selected.emit({"title": CourierCard.title(ctx.repo, ctx.state(), id),
				"obj": {"kind": "courier", "id": id}})
		"landmark":
			var cell := int(picked["cell"])
			if army != "":
				army = ""
				armies = []
				_refresh_hud()
			burg = ""
			_show_ring("")
			_set_province("")
			var m := Elevation.landmark_at(ctx.repo, cell)
			object_selected.emit({"title": String(m.get("name", "")),
				"lines": MapObjects.landmark_lines(ctx.repo, ctx.state(), cell),
				"ask": "", "obj": {"kind": "landmark", "cell": cell}})
		_:
			clear()


## Shift-click (spec 2026-10-07-army-split-and-ground §5.6): one of the
## player's units in or out of the selection; anything else is ignored.
func toggle_pick(picked: Dictionary) -> void:
	if view.opens_stack(picked): return
	if String(picked.get("kind", "")) != "army" or not _mine(String(picked["code"])):
		return
	var code := String(picked["code"])
	var codes := armies.duplicate()
	if codes.has(code):
		codes.erase(code)
	else:
		codes.append(code)
	_select_armies(codes)


## A drag box (design px): every LAND unit of the player's whose piece it
## touches (spec §5.6; a piece is drawn at every zoom), sorted; `add` (a Shift
## drag) keeps the units already selected. A held box lights these codes
## before release (box_codes); the release selects them.
func select_box(r: Rect2, add := false) -> void:
	_select_armies(box_codes(r, add))


func box_codes(r: Rect2, add := false) -> Array:
	var codes: Array = armies.duplicate() if add else []
	var rects: Dictionary = view.unit_rects()
	for code: String in rects:
		if (rects[code] as Rect2).intersects(r) and not codes.has(code):
			codes.append(code)
	codes = codes.filter(func(c: String) -> bool: return _mine(c) and String(Units.row(
		ctx.repo, c, ctx.state()).get("is_naval", "0")) != "1")
	codes.sort()
	return codes


## While a drag box is held, the units its release would select (else []).
var box_lit: Array = []


func lit() -> Array: return box_lit if view.box_rect.has_area() else armies


## The pieces' glow: the selection, or a held box's preview, whose units not yet
## selected glow at map3d_unit_glow_preview of the light (the shader's `dim`).
## ponytail: a saved battle group's figure glows keep full light; dim them too if that reads wrong.
func light(units: Map3DLayerUnits) -> void:
	units.set_selected(lit())
	for code: String in lit():
		var host := units.built_piece(code).get("node") as Node3D
		var glow := host.get_node_or_null(Map3DUnitGlow.NAME) as GeometryInstance3D if host != null else null
		if glow != null:
			glow.set_instance_shader_parameter("dim", 1.0 if armies.has(code) else ctx.repo.bal("map3d_unit_glow_preview"))


## A plain click on a member of an army selects the whole army, the clicked
## one first (spec 2026-11-27-army-groups-design); else the unit alone.
func group_with(code: String) -> Array:
	var state := ctx.state()
	var id := ArmyGroups.group_of(state, code) if state != null else ""
	if id == "":
		return [code]
	var codes: Array = [code]
	for c: String in state.army_groups[id]["members"]:
		if c != code and ArmyGroups.eligible(ctx.repo, state, c):   # one fallen today is gone already
			codes.append(c)
	return codes


## The selection becomes `codes` (an army's SELECT on its card).
func select_armies(codes: Array) -> void:
	_select_armies(codes.filter(func(c: String) -> bool: return _mine(c)))


func _mine(code: String) -> bool:
	return String(Units.row(ctx.repo, code, ctx.state()).get("kingdom_code", "")) \
		== ctx.repo.resolve_realm("player_realm")


## The selection becomes `codes`; the card shows the first, or closes on none.
func _select_armies(codes: Array) -> void:
	var had := king or burg != "" or province != "" or manor >= 0 or army != ""
	king = false
	view.select_king(false)
	armies = codes
	army = String(armies[0]) if not armies.is_empty() else ""
	burg = ""
	_show_ring("")
	_set_province("")
	_refresh_hud()
	if army != "":
		object_selected.emit({"title": MapObjects.label_of(ctx.repo, {"kind": "army", "code": army}),
			"obj": {"kind": "army", "code": army, "codes": armies.duplicate()}})
	elif had:
		object_selected.emit({})


## Forget the selection (the card was closed, or the sea clicked).
func clear() -> void:
	var had_king := king
	king = false
	if view != null:
		view.select_king(false)
	var had := had_king or burg != "" or province != "" or manor >= 0 or army != ""
	if army != "":
		army = ""
		armies = []
		_refresh_hud()
	burg = ""
	_show_ring("")
	_set_province("")
	if had:
		object_selected.emit({})


## Leaving MANORS forgets the clicked manor and its gold outline.
func forget_manor() -> void:
	if manor >= 0:
		manor = -1
		if ctx != null:
			redraw()


## The clicked province's outline — its own seam EMPHASISED: the same dark
## dashes at full ink and heavier ("黄色实心线…不需要这个，
## 它本身就是一个黑色的虚线，你highlight那个黑色虚线即可"); under a theme the
## clicked manor's stays solid gold over the borders.
func redraw() -> void:
	var repo := ctx.repo
	var ls: Array = []
	if manor >= 0 and repo.cells.has(manor):
		var pts := PackedVector2Array()
		for vid in (repo.cells[manor]["vertex_ids"] as PackedInt32Array):
			pts.append(Map3DGeometry.pack_to_world(ctx.meta, repo.vertices[vid] as Vector2))
		if pts.size() >= 3:
			pts.append(pts[0])
			ls.append(Map3DGeometry.resample(pts, ctx.line_step()))
	elif province != "":
		var steps := int(repo.bal("map_border_smoothing_steps"))
		for loop: PackedVector2Array in MapOwnership.province_loops(repo, ctx.state(), province):
			if loop.size() < 3:
				continue
			var pts := PackedVector2Array()
			for p in MapGeometry.smooth_closed_through(loop, steps):
				pts.append(Map3DGeometry.pack_to_world(ctx.meta, p))
			pts.append(pts[0])
			ls.append(Map3DGeometry.resample(pts, ctx.line_step()))
	# a clicked manor in gold, a clicked province by its own seam emphasised
	lines.set_lines("Selection", ls, Map3DLayerLines.SELECTION_MANOR if manor >= 0
		else Map3DLayerLines.SELECTION_PROVINCE, Map3DPriority.SELECTION)


func _set_province(code: String) -> void:
	if code == province and manor < 0:
		return
	province = code
	manor = -1
	if ctx != null:
		redraw()


func _show_ring(code: String) -> void:
	if markers != null:
		markers.show_selected(code)


func _refresh_hud() -> void:
	if view != null:
		view.refresh_hud()
