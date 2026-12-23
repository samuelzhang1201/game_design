class_name Map3DSelection
extends RefCounted
## What the player clicked on the 3D map: a settlement
## (its gold ring), a province or — under MANORS — a manor (its gold outline),
## a regiment or a landmark, and the signals it sends for each. The
## view re-emits them under its own names.

signal object_selected(entry: Dictionary)
signal province_selected(province_code: String)
## A regiment's order menu, a click on the king, a committed march's end ring.
signal army_menu_requested(code: String, at: Vector2)
signal king_menu_requested(at: Vector2)
signal route_clicked(code: String, at: Vector2)
## Where on the pack a left click landed: an order being aimed needs the ground.
signal ground_clicked(pack_px: Vector2, screen_px: Vector2)
## A right click on open ground: SpyOrderMenu's "Send a spy here".
signal ground_menu_requested(pack_px: Vector2, screen_px: Vector2)
## A click on a battle's mark at far zoom.
signal battle_clicked(id: int)
## What glows changed (the selection, a held box): the pieces and the HUD follow it.
signal lit_changed

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The graphics tier this part follows (Map3DQualityView); unset at bind: high's.
var qual: Map3DQualityView
var lines: Map3DLayerLines
var markers: Map3DLayerSettlements
## The order being aimed (a click that ends an aim selects nothing), what a
## point names, the HUD's counters and stacks, and the king's piece.
var aim: Map3DAim
var picker: Map3DPicker
var hud: Map3DHud
var king_piece: Map3DKing
## The UI bridge's copied snapshot (Map3DView.apply_snapshot): the king's card reads it.
var snapshot: Dictionary = {}
var province := ""
var burg := ""
## The manor cell clicked under a theme, -1 for none.
var manor := -1
var king := false
var army := ""
## The units selected together; [army] after a plain click.
var armies: Array = []


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, p_lines: Map3DLayerLines, p_markers: Map3DLayerSettlements,
		p_aim: Map3DAim, p_picker: Map3DPicker, p_hud: Map3DHud, p_king: Map3DKing,
		p_qual: Map3DQualityView = null) -> void:
	ctx = p_ctx
	cam = p_cam
	game = p_game
	qual = p_qual if p_qual != null else Map3DQualityView.new(p_ctx.repo)
	lines = p_lines
	markers = p_markers
	aim = p_aim
	picker = p_picker
	hud = p_hud
	king_piece = p_king


## A left click at `pos` (design px): its ground goes out (an aimed order wants
## it), then — unless that click ended an aim — what it hit is selected.
func select_at(pos: Vector2) -> void:
	var hit: Variant = cam.ground_at(pos)
	var at: Variant = null if hit == null else (ctx.to_pack(Vector2((hit as Vector3).x, (hit as Vector3).z)) as Variant)
	var was_aiming := aim.aiming  # the click that ends an aim selects nothing
	if at != null: ground_clicked.emit(at, pos)
	if not was_aiming: click(picker.pick_at(pos), pos)


## A right click at `pos`: true when a regiment was under it (its order menu
## opens) or the ground was hit (SpyOrderMenu's "Send a spy here" opens);
## false only over the sky.
func right_click(pos: Vector2) -> bool:
	var picked := picker.pick_at(pos)
	if _opens_stack(picked): return true
	if String(picked.get("kind", "")) == "king":
		select(picked)
		king_menu_requested.emit(pos)
		return true
	if String(picked.get("kind", "")) == "army":
		army_menu_requested.emit(String(picked["code"]), pos)
		return true
	var hit: Variant = cam.ground_at(pos)
	if hit == null:
		return false
	ground_menu_requested.emit(ctx.to_pack(Vector2((hit as Vector3).x, (hit as Vector3).z)), pos)
	return true


## Shift + left click: the unit under `pos` in or out of the selection.
func toggle_at(pos: Vector2) -> void: toggle_pick(picker.pick_at(pos))


func _opens_stack(picked: Dictionary) -> bool: return hud != null and hud.armies().opens_stack(picked)


func _select_king(on: bool) -> void:
	if king_piece != null:
		king_piece.selected = on


## A left click. On one of the player's regiments it selects him AND opens
## his orders (MARCH is then aimed with a ruler and confirmed after the next left
## click); on a stack of far symbols it opens the stack, on a battle's mark it turns the camera
## there, and the selection stays;
## anywhere else it selects what it hit. `pos` is design px.
func click(picked: Dictionary, pos: Vector2) -> void:
	if _opens_stack(picked): return
	if String(picked.get("kind", "")) == "route":
		route_clicked.emit(String(picked["code"]), pos)
		return
	if String(picked.get("kind", "")) == "battle":
		battle_clicked.emit(int(picked["id"]))
		return
	select(picked)
	if String(picked.get("kind", "")) == "army":
		army_menu_requested.emit(String(picked["code"]), pos)
	elif String(picked.get("kind", "")) == "king":
		king_menu_requested.emit(pos)


## The click: a settlement opens its card, land names its province (its
## manor under a theme), the sea clears.
func select(picked: Dictionary) -> void:
	if picked.is_empty():
		clear()
		return
	king = String(picked.get("kind", "")) == "king"
	_select_king(king)
	match String(picked.get("kind", "")):
		"king":
			army = ""
			armies = []
			burg = ""
			_show_ring("")
			_set_province("")
			_refresh_hud()
			object_selected.emit(Map3DKing.entry(snapshot, ctx.repo, game.state()))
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
			object_selected.emit({"title": CourierCard.title(ctx.repo, game.state(), id),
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
				"lines": MapObjects.landmark_lines(ctx.repo, game.state(), cell),
				"ask": "", "obj": {"kind": "landmark", "cell": cell}})
		_:
			clear()


## Shift-click: one of the
## player's units in or out of the selection; anything else is ignored.
func toggle_pick(picked: Dictionary) -> void:
	if _opens_stack(picked): return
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
## touches (a piece is drawn at every zoom), sorted; `add` (a Shift drag)
## keeps the units already selected. A held box lights these codes before
## release (box_codes); the release selects them.
func select_box(r: Rect2, add := false) -> void:
	_select_armies(box_codes(r, add))


func box_codes(r: Rect2, add := false) -> Array:
	var codes: Array = armies.duplicate() if add else []
	var rects: Dictionary = hud.armies().unit_rects()
	for code: String in rects:
		if (rects[code] as Rect2).intersects(r) and not codes.has(code):
			codes.append(code)
	codes = codes.filter(func(c: String) -> bool: return _mine(c) and String(Units.row(
		ctx.repo, c, game.state()).get("is_naval", "0")) != "1")
	codes.sort()
	return codes


## While a drag box is held, the units its release would select (else []).
var box_lit: Array = []
## The held box is a Shift drag: its preview keeps the selection.
var box_add := false
## The box being drawn, design px (Map3DInput; the HUD draws it).
var box_rect := Rect2():
	set(v):
		box_rect = v
		if ctx != null:
			box_lit = box_codes(v, box_add) if v.has_area() else []
			lit_changed.emit()


func lit() -> Array: return box_lit if box_rect.has_area() else armies


## The pieces' glow: the selection, or a held box's preview, whose units not yet
## selected glow at map3d_unit_glow_preview of the light (the shader's `dim`).
## ponytail: a saved battle group's figure glows keep full light; dim them too if that reads wrong.
func light(units: Map3DLayerUnits) -> void:
	units.set_selected(lit())
	for code: String in lit():
		var built := units.built_piece(code)
		var host := built.build.node if built != null else null
		var glow := host.get_node_or_null(Map3DUnitGlow.NAME) as GeometryInstance3D if host != null else null
		if glow != null:
			glow.set_instance_shader_parameter("dim", 1.0 if armies.has(code) else ctx.repo.bal("map3d_unit_glow_preview"))


## A plain click on a member of an army selects the whole army, the clicked
## one first; else the unit alone.
func group_with(code: String) -> Array:
	var state := game.state()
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
	return String(Units.row(ctx.repo, code, game.state()).get("kingdom_code", "")) \
		== ctx.repo.resolve_realm("player_realm")


## The selection becomes `codes`; the card shows the first, or closes on none.
func _select_armies(codes: Array) -> void:
	var had := king or burg != "" or province != "" or manor >= 0 or army != ""
	king = false
	_select_king(false)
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
	_select_king(false)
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
## dashes at full ink and heavier (the border is already a black dashed line; it is lit, not
## replaced by a solid one); under a theme the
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
			ls.append(Map3DGeometry.resample(pts, qual.line_step()))
	elif province != "":
		var steps := int(repo.bal("map_border_smoothing_steps"))
		for loop: PackedVector2Array in MapOwnership.province_loops(repo, game.state(), province):
			if loop.size() < 3:
				continue
			var pts := PackedVector2Array()
			for p in MapGeometry.smooth_closed_through(loop, steps):
				pts.append(Map3DGeometry.pack_to_world(ctx.meta, p))
			pts.append(pts[0])
			ls.append(Map3DGeometry.resample(pts, qual.line_step()))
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
	lit_changed.emit()
