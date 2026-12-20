@tool
class_name Map3DUnitSymbols
extends Resource
## Normalized original ink paths, shared by the map and its legend.

## A stack shows two or three cards for two or three units, four for four and more.
const MAX_CARDS := 4

@export var glyphs: Dictionary = {}
@export var frames: Dictionary = {}
@export var labels: Dictionary = {}
@export var legend_keys: PackedStringArray = []
@export var marker_size := Vector2.ZERO
@export var line_px := 0.0
@export var frame_px := 0.0
## How far each card of a stack stands behind the one before it.
@export var card_step := Vector2.ZERO
@export var dash_px := 0.0
@export var ink := Color()
@export var paper := Color()
@export var selected_ink := Color()
@export var font: Font
@export var font_px := 0


func arm_of(repo: DataRepository, reg: Dictionary) -> String:
	var arm := "fleet" if String(reg.get("is_naval", "0")) == "1" else String(reg.get("organization_arm", MapRegiments.regiment_arm(repo, reg)))
	return arm if glyphs.has(arm) else "unknown"


## A realm's hue on its units' frames: the tunics' family, at one lightness for every realm.
func hue_of(repo: DataRepository, realm: String) -> Color:
	return Map3DUnitDress.tint(MapPalette.color_of(repo, realm), repo.bal("map3d_unit_symbol_sat"), repo.bal("map3d_unit_symbol_lum"))


## What a unit's symbol is grouped, drawn and picked by, its frame in `hue`; never its men.
func point_of(repo: DataRepository, reg: Dictionary, pos: Vector2, hue: Color) -> Dictionary:
	var realm := String(reg.get("kingdom_code", ""))
	var frame := "own" if realm == repo.resolve_realm("player_realm") else "hostile"
	return {"code": String(reg.get("regiment_code", "")), "pos": pos, "arm": arm_of(repo, reg), "frame": frame,
		"side": frame + ":" + realm, "royal": String(reg.get("is_royal", "0")) == "1",
		"naval": String(reg.get("is_naval", "0")) == "1",
		"ink": hue}


## A last-known unit: no arm, and no realm's hue, for neither is known to stand there now.
func ghost_of(code: String, pos: Vector2) -> Dictionary:
	return {"code": code, "pos": pos, "arm": "unknown", "frame": "ghost", "side": "ghost", "royal": false, "naval": false, "ink": ink}


## The ground one stack keeps to itself, design px: its cards and the gap round them.
func cell(repo: DataRepository) -> Vector2:
	return marker_size + (card_step * (MAX_CARDS - 1)).abs() + Vector2.ONE * repo.bal("map_army_stack_gap_px")


## One marker a stack, each on its lead's own ground. Only stacks of different
## sides can meet there (Map3DUnitStacks keeps one side's apart): own, then
## hostile, then last known, each later one takes the nearest clear place within
## map3d_unit_stack_nudge_px, on land where `on_land` finds any. All of them step
## off `taken`, the boxes of what the player asked to read there (MANORS' badges).
func layout(repo: DataRepository, stacks: Array, on_land := Callable(), taken: Array = []) -> Array:
	var rank := {"own": 0, "hostile": 1, "ghost": 2}
	var order := stacks.duplicate()
	order.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var x: Dictionary = a["lead"]
		var y: Dictionary = b["lead"]
		return rank[x["frame"]] < rank[y["frame"]] if x["frame"] != y["frame"] else String(x["code"]) < String(y["code"]))
	var size := cell(repo)
	var boxes := order.map(func(s: Dictionary) -> Rect2: return Rect2((s["lead"]["pos"] as Vector2) - size * 0.5, size))
	var afloat := order.map(func(s: Dictionary) -> bool: return s["lead"]["naval"])
	var never := order.map(func(_s: Dictionary) -> bool: return false)
	var offsets := Map3DDeclutter.place(boxes, never, taken, repo.bal("map3d_declutter_step_px"),
		repo.bal("map3d_unit_stack_nudge_px"), on_land, afloat)
	var out: Array = []
	for i: int in order.size():
		out.append(marker(order[i]["members"], order[i]["lead"]["pos"], offsets[i]))
	return out


## The symbol of `members` (point_of, ghost_of), `offset` from their place `at`.
func marker(members: Array, at: Vector2, offset := Vector2.ZERO) -> Map3DSymbolMarker:
	var top := Map3DUnitStacks.top(members)
	var cards := mini(members.size(), MAX_CARDS)
	var symbol_rect := Rect2(at + offset - marker_size * 0.5, marker_size)
	var rect := symbol_rect.merge(Rect2(symbol_rect.position + card_step * (cards - 1), marker_size))
	if top["royal"]:
		for path: PackedVector2Array in (glyphs.get("royal", {}) as Dictionary).get("lines", []):
			for point: Vector2 in _points(path, symbol_rect): rect = rect.expand(point)
	var out := Map3DSymbolMarker.new()
	out.code = String(top["code"])
	out.codes.assign(members.map(func(m: Dictionary) -> String: return String(m["code"])))
	out.cards = cards
	out.pos = rect.get_center()
	out.anchor = at
	out.arm = String(top["arm"])
	out.frame = String(top["frame"])
	out.royal = bool(top["royal"])
	out.ink = top["ink"]
	out.symbol_rect = symbol_rect
	out.rect = rect
	return out


## The frame in `hue` (the realm's; none: plain ink), the arm in ink; a stack's
## other cards show behind it. Selected, all of it is in the selected ink.
func draw_symbol(canvas: CanvasItem, rect: Rect2, arm: String, frame: String, royal := false, selected := false,
		hue := ink, cards := 1) -> void:
	var color := selected_ink if selected else ink
	var edge := selected_ink if selected else hue
	for card: int in range(cards - 1, -1, -1):
		var outline := _points(frames.get(frame, PackedVector2Array()), Rect2(rect.position + card_step * card, rect.size))
		if outline.size() <= 2: break
		canvas.draw_colored_polygon(outline, paper)
		if frame == "ghost": MapRuler.dashed_path(canvas, outline, edge, frame_px, dash_px)
		else: canvas.draw_polyline(outline, edge, frame_px, true)
	if arm != "": _draw_glyph(canvas, rect, arm, color)
	if royal: _draw_glyph(canvas, rect, "royal", color)


func _draw_glyph(canvas: CanvasItem, rect: Rect2, key: String, color: Color) -> void:
	var glyph: Dictionary = glyphs.get(key, glyphs.get("unknown", {}))
	for polygon: PackedVector2Array in glyph.get("paper", []):
		canvas.draw_colored_polygon(_points(polygon, rect), paper)
	for path: PackedVector2Array in glyph.get("lines", []):
		canvas.draw_polyline(_points(path, rect), color, line_px, true)
	for polygon: PackedVector2Array in glyph.get("fills", []):
		canvas.draw_colored_polygon(_points(polygon, rect), color)
	var text := String(glyph.get("text", ""))
	if text != "" and font != null:
		var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px).x
		DrawText.line(canvas, font, rect.get_center() + Vector2(-width * 0.5, font_px * 0.35), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_px, color)


func _points(path: PackedVector2Array, rect: Rect2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for point: Vector2 in path: out.append(rect.get_center() + point * rect.size * 0.5)
	return out
