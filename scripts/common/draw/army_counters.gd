class_name ArmyCounters
extends RefCounted
## The flat counter of a unit that has NO 3D piece on the map — a fleet: a
## glyph square
## (waves for a fleet; swords, or a crown for the household — the roster's
## `is_royal` — for a land unit with no model) joined to a box in the realm's
## hue stating its headcount. A land unit is its 3D piece alone, with no
## counter, chip, bar or number over it. Nothing is merged
## into one counter.
## Every colour and size is political_palette.csv army_* / balance.csv
## map_army_*.


## A unit to give a counter.
class Unit:
	var reg: Dictionary = {}  ## MapRegiments' row
	var pos := Vector2.ZERO  ## the map's screen px
	var text := ""  ## what the counter says; "": its headcount

	static func at(p_reg: Dictionary, p_pos: Vector2, p_text := "") -> Unit:
		var out := Unit.new()
		out.reg = p_reg
		out.pos = p_pos
		out.text = p_text
		return out


## The counters for `points` at
## height `h`: an ArmyCounter a unit. Spread by Map3DDeclutter in priority order — `first` (the
## selected codes), the royal household, then by men, then by code — so no
## counter covers an obstacle (a settlement mark, a 3D piece) or another: the
## first never moves, each other takes the nearest clear place out to
## map3d_declutter_max_px, else the clearest it found (never hidden). Two
## counters stand at least map_army_stack_gap_px apart, rim to rim: each box is
## grown by its drawn rim (outline_px) and half the gap for the spreading.
static func layout(repo: DataRepository, points: Array[Unit], h: float, obstacles: Array,
		first: Array = []) -> Array:
	var mine := repo.resolve_realm("player_realm")
	var pad := repo.bal("map_army_count_pad_px")
	var font := UiPalette.body_font()
	var out: Array = []
	var colors: Dictionary = {}  # kingdom -> count_color, once a layout
	for p in points:
		var r := p.reg
		var sp := p.pos
		var code := String(r["regiment_code"])
		var strength := MapRegiments.regiment_personnel(repo, r)
		var naval := String(r.get("is_naval", "0")) == "1"
		var royal := String(r.get("is_royal", "0")) == "1"
		var text := p.text if p.text != "" else str(int(strength))  # a fogged foe's: an estimate (Map3DHudArmies)
		var font_px := maxi(int(round(h * repo.bal("map_army_font_frac"))), 1)
		var count_w := maxf(h, ManorBadges.text_width(font, text, font_px) + pad * 2.0)
		var w := h + count_w
		var kingdom := String(r.get("kingdom_code", mine))
		if not colors.has(kingdom):
			colors[kingdom] = count_color(repo, kingdom)
		var c := ArmyCounter.new()
		c.code = code
		c.pos = sp
		c.size = strength
		c.text = text
		c.font_px = font_px
		c.rect = Rect2(sp - Vector2(w, h) / 2.0, Vector2(w, h))
		c.glyph = "fleet" if naval else ("crown" if royal else "army")
		c.piece = MapRegiments.army_piece(repo, r)
		c.color = colors[kingdom]
		c.naval = naval
		c.royal = royal
		out.append(c)
	# Priority: the selected, the royal household, then by men, then code.
	out.sort_custom(func(a: ArmyCounter, b: ArmyCounter) -> bool:
		var sa := first.has(a.code)
		var sb := first.has(b.code)
		if sa != sb:
			return sa
		if a.royal != b.royal:
			return a.royal
		if a.size != b.size:
			return a.size > b.size
		return a.code < b.code)
	var room := outline_px(repo) + repo.bal("map_army_stack_gap_px") * 0.5
	var boxes: Array = out.map(func(m: ArmyCounter) -> Rect2: return m.rect.grow(room))
	var hide: Array = out.map(func(_m: ArmyCounter) -> bool: return false)
	var offs := Map3DDeclutter.place(boxes, hide, obstacles, repo.bal("map3d_declutter_step_px"),
		repo.bal("map3d_declutter_max_px"))
	var kept: Array = []
	for i in out.size():
		if offs[i] == null:
			continue
		var m: ArmyCounter = out[i]
		var rect := Rect2(m.rect.position + (offs[i] as Vector2), m.rect.size)
		m.rect = rect
		m.pos += offs[i] as Vector2
		m.icon = Rect2(rect.position, Vector2(h, h))
		m.count = Rect2(rect.position + Vector2(h, 0.0), Vector2(rect.size.x - h, h))
		kept.append(m)
	return kept


## The colour of a realm's headcount box: the realm's own hue, its saturation
## held between map_army_count_sat and map_army_count_sat_max and set at
## map_army_count_val, so the box reads as a solid counter over that realm's
## pale wash rather than disappearing into it — and never as a sign-board
## (an uncapped cyan box reads as a web badge).
static func count_color(repo: DataRepository, kingdom_code: String) -> Color:
	var c := MapPalette.color_of(repo, kingdom_code)
	var top := repo.bal("map_army_count_sat_max") if repo.balance.has("map_army_count_sat_max") else 1.0
	return Color.from_hsv(c.h, clampf(c.s, repo.bal("map_army_count_sat"), top),
		repo.bal("map_army_count_val"))


## How far a counter's drawn rim (the ring in its realm's hue) stands outside
## its rect, design px.
static func outline_px(repo: DataRepository) -> float:
	return repo.bal("map_army_outline_px")


## Draw `markers` (ArmyCounters from layout) on `ci`; each counter whose code is in
## `selected` is outlined in gold.
static func draw(ci: CanvasItem, repo: DataRepository, markers: Array, selected: Array = []) -> void:
	if markers.is_empty():
		return
	var outline := MapPalette.named(repo, "army_outline")
	var icon_bg := MapPalette.named(repo, "army_icon_bg")
	var glyph_ink := MapPalette.named(repo, "army_glyph")
	var count_ink := MapPalette.named(repo, "army_count_ink")
	# a dark token printed on the sheet, ringed in its realm's hue (the realm
	# still tells the counters apart)
	var token := MapPalette.named(repo, "army_count_box")
	var line := outline_px(repo)
	var glyph_frac := repo.bal("map_army_glyph_frac")
	var font := UiPalette.body_font()
	for m: ArmyCounter in markers:
		ci.draw_rect(m.icon.merge(m.count).grow(line), m.color)
		ci.draw_rect(m.icon, icon_bg)
		ci.draw_rect(m.count, token)
		ci.draw_line(Vector2(m.icon.end.x, m.icon.position.y), Vector2(m.icon.end.x, m.icon.end.y),
			outline, line)
		ResourceIcon.draw_icon(ci, m.glyph, m.icon.get_center(),
			m.icon.size.y * glyph_frac, glyph_ink)
		ManorBadges.draw_centered_text(ci, font, m.count, m.text, m.font_px, count_ink)
		if selected.has(m.code):
			ci.draw_rect(m.rect.grow(line + 1.0), UiPalette.GOLD, false, 2.0)
