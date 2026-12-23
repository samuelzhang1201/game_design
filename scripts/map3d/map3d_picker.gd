class_name Map3DPicker
extends RefCounted
## What a point of the 3D view names, and the hover: the
## pick ranking of the click and the hover, the index bitmaps under the ground,
## and the hover's name beside the cursor and the hovered kingdom. The view
## re-emits kingdom_changed as its own country_hovered.

signal kingdom_changed(code: String)

const TOOLTIP_OFFSET := Vector2(20.0, 24.0)

var ctx: Map3DContext
## The camera this part reads (Map3DCameraView), given at bind.
var cam: Map3DCameraView
## The game this part draws (Map3DGameView), given at bind.
var game: Map3DGameView
## The owners of what is on screen: the HUD's counters, badges, landmarks and
## route ends, the regiments and couriers as drawn, the king; how the map
## shows itself.
var hud: Map3DHud
var units: Map3DLayerUnits
var couriers: Map3DLayerCouriers
var king: Map3DKing
var mode: Map3DDisplayMode
var tooltip: Label
var borders: Map3DLayerBorders
var _province_image: Image
var _cell_image: Image
var _hover_pos := Vector2.ZERO
var _hover_pending := false
var _hover_kingdom := ""
var _hover_obj: Dictionary = {}


func bind(p_ctx: Map3DContext, p_cam: Map3DCameraView, p_game: Map3DGameView, p_tooltip: Label, p_borders: Map3DLayerBorders, p_hud: Map3DHud,
		p_units: Map3DLayerUnits, p_couriers: Map3DLayerCouriers, p_king: Map3DKing, p_mode: Map3DDisplayMode) -> void:
	ctx = p_ctx
	cam = p_cam
	game = p_game
	tooltip = p_tooltip
	borders = p_borders
	hud = p_hud
	units = p_units
	couriers = p_couriers
	king = p_king
	mode = p_mode


## What a click at `pos` picks, {} for the sea or the sky: {"kind": "burg",
## "code"} for a settlement within its reach (Map3DCameraView.pick_reach_px) or
## under its output badge; {"kind": "province", "code"} for the province under
## it, or {"kind": "manor", "cell"} under MANORS; and what stands on the map:
## "king", "army" (army_pick), "battle", "route", "courier", "landmark".
##
## Only a SHOWN settlement is picked: a burg whose
## camera distance has reached its tier's max_view_m x the ring's fade_start
## — where settlement_ring.gdshader begins to fade it — is skipped, so a
## click on a thinned village's empty spot names the province under it.
##
## The burg distance is measured in SCREEN px (the camera's own projection of
## each burg's ground point), not by unprojecting the click to world XZ and
## comparing world distances: at a steep near-zoom grazing angle a small
## terrain-height error swings the raycast's XZ landing point by far more
## than a town's own on-screen reach, so a world-space reach would either pick
## nothing or have to be absurdly generous.
## Screen space matches what the player is actually aiming at.
##
## What is drawn over the rest is asked first: a far symbol, the king, a piece's
## own figures; then what stands on the ground under `pos`, and the ground last.
func pick_at(pos: Vector2) -> Dictionary:
	var battle := hud.battles().battle_at(pos)
	if battle >= 0:
		return {"kind": "battle", "id": battle}
	var armies: Array = hud.armies().markers() if mode.symbols else []
	# A far symbol is clicked where it is drawn, over the king's far figure, a town's centre or the sky.
	for i: int in range(armies.size() - 1, -1, -1):  # later ink is painted on top
		if (armies[i] as ArmyMark).rect.has_point(pos): return army_pick(armies[i])
	if king.screen_rect().has_point(pos) and king.screen_rect().has_area():
		return {"kind": "king"}
	var badges := hud.badges().badges().filter(func(b: ManorBadge) -> bool: return b.rect.has_point(pos))
	# Pieces round a town overlap on screen (the near one's box over the far
	# one's figures): the piece whose FIGURES the click's ray
	# meets first is the one drawn there, and takes the click over the town
	# under it — against the sky too. A badge is drawn over the pieces.
	if not mode.symbols and badges.is_empty():
		var front := _front_piece(hud.armies().unit_rects(), pos)
		if front != "":
			return {"kind": "army", "code": front}
	var hit: Variant = cam.ground_at(pos)
	if hit == null:
		return {}
	var near := _settlement_at(pos)
	var town_d := float(near[1])
	for b: ManorBadge in badges:  # a town's output badge under the click counts as its dot
		town_d = minf(town_d, b.rect.get_center().distance_to(pos))
	if not mode.symbols: armies = hud.armies().markers()
	var army := _army_at(pos, armies, not badges.is_empty(), town_d)
	if not army.is_empty():
		return army
	# A committed march's end ring opens its route.
	for e: ArmyMark in hud.armies().route_ends():
		if e.pos.distance_to(pos) <= ctx.repo.bal("map_army_pick_px"):
			return {"kind": "route", "code": e.code}
	# A courier on the road ranks before the settlements; one not yet ridden
	# stands in the capital, and the town under him wins.
	var riding := _courier_at(pos, false)
	if riding >= 0:
		return {"kind": "courier", "id": riding}
	# An output badge names the settlement whose output it shows, over whatever lies under it.
	if not badges.is_empty():
		return {"kind": "burg", "code": (badges[0] as ManorBadge).burg}
	if String(near[0]) != "":
		return {"kind": "burg", "code": String(near[0])}
	var waiting := _courier_at(pos, true)
	if waiting >= 0:
		return {"kind": "courier", "id": waiting}
	var landmark := _landmark_at(pos)
	if landmark >= 0:
		return {"kind": "landmark", "cell": landmark}
	return _land_at(ctx.to_pack(Vector2((hit as Vector3).x, (hit as Vector3).z)))


## The regiment a click on the ground at `pos` picks, {} for none: its 3D piece
## or its marker of `armies` (a far symbol, a fleet's counter). A regiment is
## quartered IN a town, beside its point: where a town's dot is in reach too
## (`town_d` px away), the nearer of the two centres takes the click. A badge is
## drawn OVER the pieces and the symbols, so a click on one (`on_badge`) is
## never theirs.
func _army_at(pos: Vector2, armies: Array, on_badge: bool, town_d: float) -> Dictionary:
	var rects: Dictionary = {}
	var symbols: Dictionary = {}  # a far symbol's code -> it: what it picks may be a whole stack
	if not on_badge and mode.symbols:
		for marker: ArmyMark in armies:
			symbols[marker.code] = marker
			rects[marker.code] = marker.rect
	elif not on_badge:
		rects = hud.armies().unit_rects()
	var piece := _soldier_at(units, mode, rects, pos)  # where blocks overlap on screen the soldier under the click names his unit
	if piece != "":
		return {"kind": "army", "code": piece}
	# the piece whose box holds the click (the nearest centre among several);
	# far out a piece is a few px, so then one within map_army_pick_px of it
	piece = nearest_piece(rects, pos, 0.0)
	if piece != "" and (rects[piece] as Rect2).get_center().distance_to(pos) < town_d:
		return {"kind": "army", "code": piece}
	for i in range(armies.size() - 1, -1, -1):
		var box := (armies[i] as ArmyMark).rect
		if box.has_point(pos) and box.get_center().distance_to(pos) < town_d:
			return army_pick(armies[i])
	var reach := ctx.repo.bal("map_army_pick_px")
	piece = nearest_piece(rects, pos, reach)
	if piece != "" and (rects[piece] as Rect2).get_center().distance_to(pos) < town_d:
		return army_pick(symbols[piece]) if symbols.has(piece) else {"kind": "army", "code": piece}
	for i in range(armies.size() - 1, -1, -1):
		var d := (armies[i] as ArmyMark).pos.distance_to(pos)
		if d <= reach and d < town_d:
			return army_pick(armies[i])
	return {}


## The courier drawn at `pos`, one still `waiting` to ride or one on the road
## (the lowest id among several); -1 for none.
func _courier_at(pos: Vector2, waiting: bool) -> int:
	var drawn: Dictionary = couriers.screen_rects()
	var best := -1
	for id: int in drawn:
		var box := drawn[id] as Map3DCourierBox
		if box.waiting == waiting and box.rect.has_point(pos) and (best < 0 or id < best):
			best = id
	return best


## The manor of the high or low point at `pos` (under HEIGHTS), a mark's own box
## before its grown one; -1 for none.
func _landmark_at(pos: Vector2) -> int:
	var marks := hud.landmarks().marks() if mode.heat_on() else []
	for grow: float in [0.0, ctx.repo.bal("map3d_pick_px") * 0.5]:
		for mk: Map3DLandmarkMark in marks:
			if mk.rect.grow(grow).has_point(pos):
				return mk.cell
	return -1


## What the land at a pack pixel is: its manor under MANORS, its province otherwise, {} off the land.
func _land_at(pack_px: Vector2) -> Dictionary:
	if mode.theme == "manors":
		var cell := cell_at(pack_px)
		return {"kind": "manor", "cell": cell} if cell >= 0 else {}
	var province := province_at(pack_px)
	return {"kind": "province", "code": province} if province != "" else {}


## The unit whose drawn soldier's box holds `pos` (`figure_rects`: code ->
## Array[Rect2]); several, the one whose box's bottom edge is lowest on screen
## (nearest the camera; ties: the smaller code); "" for none.
static func figure_at(figure_rects: Dictionary, pos: Vector2) -> String:
	var best := ""
	var best_y := -INF
	for code: String in figure_rects:
		for r: Rect2 in figure_rects[code]:
			if r.has_point(pos) and (r.end.y > best_y or (r.end.y == best_y and code < best)):
				best = code
				best_y = r.end.y
	return best


## figure_at over the battle pieces among `rects` (near mode: the units layer's own boxes).
static func _soldier_at(pieces: Map3DLayerUnits, shown: Map3DDisplayMode, rects: Dictionary, pos: Vector2) -> String:
	if pieces == null or shown.symbols:
		return ""
	var figures: Dictionary = {}
	for code: String in rects:
		var piece := pieces.built_piece(code)
		figures[code] = piece.battle.figure_rects if piece != null and piece.in_battle() else []
	return figure_at(figures, pos)


## The piece whose box, grown by `reach` design px, holds `pos` with its centre
## nearest it (ties: the lower code); "" for none.
static func nearest_piece(rects: Dictionary, pos: Vector2, reach: float) -> String:
	var best := ""
	var best_d := INF
	for code: String in rects:
		var r := rects[code] as Rect2
		var d := r.get_center().distance_to(pos)
		if r.has_area() and r.grow(reach).has_point(pos) and (d < best_d or (d == best_d and code < best)):
			best = code
			best_d = d
	return best


## The piece on screen (a code in `rects`; its box alone misses a bow, a
## standard, a group's figures still walking to their places) whose FIGURES the
## ray through `pos` meets nearest the camera; "" for none (ties: the lower code).
func _front_piece(rects: Dictionary, pos: Vector2) -> String:
	if cam.camera == null:
		return ""
	var px := pos * cam.viewport_px_scale()
	var from := cam.camera.project_ray_origin(px)
	var dir := cam.camera.project_ray_normal(px)
	if units == null:
		return ""
	var best := ""
	var best_d := INF
	for code: String in rects:
		var d := ray_depth(units.built_piece(code), from, dir)
		if d < best_d or (d == best_d and d < INF and code < best):
			best = code
			best_d = d
	return best


## How far along the ray (world `from`, `dir`) the first of a piece's shown
## figures is met, by each mesh's world box; INF when it meets none.
static func ray_depth(piece: Map3DPiece, from: Vector3, dir: Vector3) -> float:
	var best := INF
	if piece == null:
		return best
	for mi: MeshInstance3D in Map3DUnits.meshes(piece.build.node):
		var box := mi.get_aabb()
		if mi.has_meta(Map3DCommanderRider.PICK_TOP):  # a commander: his horse and body, not the air round his banner
			box.size.y = minf(box.size.y, float(mi.get_meta(Map3DCommanderRider.PICK_TOP)) - box.position.y)
		var hit: Variant = (mi.global_transform * box).intersects_ray(from, dir) if mi.is_visible_in_tree() else null
		if hit != null:
			best = minf(best, from.distance_to(hit as Vector3))
	return best


## What a counter or symbol names: its own unit, or the stack of codes it stands for.
static func army_pick(m: ArmyMark) -> Dictionary:
	var codes: Array = (m as Map3DSymbolMarker).codes if m is Map3DSymbolMarker else []
	return {"kind": "army", "code": m.code} if codes.size() < 2 \
		else {"kind": "stack", "code": m.code, "codes": codes}


## The shown settlement within its pick reach of a screen point, the nearest,
## and its distance: [code, px], ["", INF] for none.
func _settlement_at(pos: Vector2) -> Array:
	var best := ""
	var best_d := INF
	for e: Dictionary in cam.projected_settlements():
		if not bool(e["shown"]):
			continue
		var d := (e["screen"] as Vector2).distance_to(pos)
		if d < best_d and d <= float(e["reach"]):
			best_d = d
			best = String(e["code"])
	return [best, best_d]


## The province at a pack pixel (the province index bitmap), "" off the land.
func province_at(pack_px: Vector2) -> String:
	if _province_image == null:
		var path := ctx.repo.province_texture_path
		if path == "" or not ResourceLoader.exists(path):
			return ""
		_province_image = (load(path) as Texture2D).get_image()
	var p := Vector2i(pack_px.floor())
	if p.x < 0 or p.y < 0 or p.x >= _province_image.get_width() or p.y >= _province_image.get_height():
		return ""
	return String(ctx.repo.province_by_id(MapIndex.id_at(_province_image, p)).get("province_code", ""))


## The manor at a pack pixel (world_cell_index.png), or -1 for water, the
## map's edge or land no manor covers.
func cell_at(pack_px: Vector2) -> int:
	if _cell_image == null:
		var path := ctx.repo.cell_texture_path
		if path == "" or not ResourceLoader.exists(path):
			return -1
		_cell_image = (load(path) as Texture2D).get_image()
	var p := Vector2i(pack_px.floor())
	if p.x < 0 or p.y < 0 or p.x >= _cell_image.get_width() or p.y >= _cell_image.get_height():
		return -1
	var id := MapIndex.id_at(_cell_image, p)
	return id if ctx.repo.manors.has(id) else -1


## The kingdom holding what a pick names, NOW (MapOwnership, so a conquest
## moves it): a settlement's province's holder, a province's holder, "" for
## the sea or the sky.
static func kingdom_of_pick(repo: DataRepository, state: GameState, picked: Dictionary) -> String:
	var province := ""
	match String(picked.get("kind", "")):
		"burg":
			province = String((repo.burgs.get(String(picked["code"]), {}) as Dictionary)
				.get("province_code", ""))
		"province":
			province = String(picked["code"])
		"manor", "landmark":
			province = MapManors.province_of(repo, int(picked["cell"]), state)
		"king":
			return repo.resolve_realm("player_realm")
		"army", "stack":
			var k := String(Units.row(repo, String(picked["code"]), state).get("kingdom_code", ""))
			return k if repo.kingdoms.has(k) else ""
	if province == "":
		return ""
	var holder := MapOwnership.owner_of(repo, state, province)
	return holder if repo.kingdoms.has(holder) else ""


## Pick the hover at `pos` on the next step().
func request(pos: Vector2) -> void:
	_hover_pos = pos
	_hover_pending = true


## Pick the hover again at the last position on the next step(): the ground
## moved under a still pointer.
func repick() -> void:
	_hover_pending = true


## Once a frame: the pending hover, picked.
func step() -> void:
	if _hover_pending:
		_hover_pending = false
		hover_pick(pick_at(_hover_pos), _hover_pos)


## A pick at `pos` (design px) as the hover: the settlement's name beside the
## cursor, and — only when it changes — the kingdom's wider outline and
## kingdom_changed. Public: tests drive it without a ray.
func hover_pick(picked: Dictionary, pos: Vector2) -> void:
	# Before bind there is no repo to name a pick with (the view clears the
	# hover before its world loads): only the empty pick, which needs none.
	if ctx == null and not picked.is_empty():
		return
	var repo: DataRepository = ctx.repo if ctx != null else null
	var state: GameState = game.state() if ctx != null else null
	var obj: Dictionary = picked if String(picked.get("kind", "")) in ["burg", "manor", "army", "battle", "landmark", "king"] else {}
	if obj != _hover_obj:
		_hover_obj = obj
		var label := __label_of(obj, repo, state)
		# a landmark's hover reads its lines, worded here (MapObjects.landmark_lines)
		if String(obj.get("kind", "")) == "landmark" and label != "":
			label += "\n" + "\n".join(Words.each(repo, state, MapObjects.landmark_lines(repo, state, int(obj["cell"]))))
		# under MANORS a manor's hover reads its bars too
		if String(obj.get("kind", "")) == "manor" and label != "":
			var bars := Words.text(repo, state, ManorBars.words_of(ManorBars.row_of(repo, state, int(obj["cell"]))))
			if bars != "":
				label += "\n" + bars
		tooltip.text = label
		tooltip.visible = label != ""
	if tooltip.visible:
		var tip := tooltip.get_combined_minimum_size()
		tooltip.size = tip
		var room := cam.view_size if ctx != null else Vector2.ZERO
		tooltip.position = (pos + TOOLTIP_OFFSET).clamp(Vector2.ZERO, (room - tip).max(Vector2.ZERO))
	var kingdom := kingdom_of_pick(repo, state, picked)
	if kingdom == _hover_kingdom:
		return
	_hover_kingdom = kingdom
	if borders != null and ctx != null:
		borders.draw_hover(kingdom)
	kingdom_changed.emit(kingdom)


func __label_of(obj: Dictionary, repo: DataRepository, state: GameState) -> String:
	match String(obj.get("kind", "")):
		"king":
			return Words.say(repo, state, "ui.king.title")
		"battle":
			return Words.say(repo, state, "ui.battle.field_at", {"place": hud.battles().field(int(obj["id"])).get("place", "")})
	return Words.text(repo, state, MapObjects.label_of(repo, obj, state))


## No hover: the pointer left, a drag began, or the view was hidden.
func clear_hover() -> void:
	_hover_pending = false
	if tooltip != null:
		hover_pick({}, Vector2.ZERO)


func hovered_kingdom() -> String:
	return _hover_kingdom


## The tooltip's text while a settlement is hovered ("" otherwise).
func hover_tooltip() -> String:
	return tooltip.text if tooltip.visible else ""


## Test seam: where the tooltip sits, in view coordinates.
func tooltip_rect() -> Rect2:
	return Rect2(tooltip.position, tooltip.get_combined_minimum_size())
