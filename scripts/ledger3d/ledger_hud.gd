# scripts/ledger3d/ledger_hud.gd
class_name LedgerHud
extends Control
## The LEDGER's sphere names, drawn on a 2D layer
## over the 3D view so they always face the screen, cut once per camera pose
## so no two overlap (the Map3DHud practice). The view hands it entries.
## An entry with `gauges` (a regiment's supplies and
## morale, a goods pool's stock) carries a row of small ring gauges, each
## with its caption, tight under its name: a name over its sphere is lifted by
## the row's height, so the row lies between the two and never covers the
## sphere. The row takes room in the cull.

## The gauge row's measures until the view styles it (balance ledger_gauge_*).
const DEFAULT_GAUGE := {"radius": 7.0, "width": 3.0, "gap": 3.0, "caption_px": 12.0}
const GAUGE_SPACING_EM := 0.9   # between two gauges of one row, in caption ems
const GAUGE_CAPTION_GAP := 3.0  # design px between a ring and its caption
const RINGS := 5                # how many distances round its star a name tries, RING_STEP_EM apart
const RING_STEP_EM := 0.6       # between two of those distances, in the name's ems
const DISC_CELL_PX := 48.0      # the disc grid's cell (design px): only speed, never which place wins

var _entries: Array = []
var _rings: Array = []
var _font: Font
var _title_font: Font
var _title_px := 20.0
var _ink := Color.WHITE
var _halo := Color.BLACK
var _px := 14.0
var _halo_px := 4
var _gauge: Dictionary = DEFAULT_GAUGE.duplicate()
var _fill := Color(0.88, 0.73, 0.42)
var _track := Color(0.29, 0.24, 0.17)
var _ring := Color(0.88, 0.73, 0.42)
var _ring_w := 3.0
var _soft_px := 0.0
var _soft_alpha := 0.0


func style(font: Font, px: float, ink: Color, halo: Color, halo_px: int) -> void:
	_font = font
	_px = px
	_ink = ink
	_halo = halo
	_halo_px = halo_px


func style_gauges(radius: float, width: float, gap: float, caption_px: float, fill: Color,
		track: Color) -> void:
	_gauge = {"radius": radius, "width": width, "gap": gap, "caption_px": caption_px}
	_fill = fill
	_track = track


func style_title(font: Font, px: float) -> void:
	_title_font = font
	_title_px = px


## The soft wide halo laid under every name and title before its crisp
## outline: a link passing behind a name fades out
## round its letters instead of cutting them.
func style_halo(soft_px: float, soft_alpha: float) -> void:
	_soft_px = soft_px
	_soft_alpha = soft_alpha


## The outline passes drawn under a name, widest first: [size px, colour] —
## the soft halo (when styled), then the crisp one.
func halo_passes() -> Array:
	var out: Array = []
	if _soft_px > float(_halo_px) and _soft_alpha > 0.0:
		out.append([int(_soft_px), Color(_halo, _soft_alpha)])
	out.append([_halo_px, _halo])
	return out


## How far a name's halo and its gauge row fade with it: its ink's alpha
## over an ordinary name's 0.8, at most whole (a dimmed star's name, and so
## its gauges, dim with the star).
static func fade_of(ink: Color) -> float:
	return minf(ink.a / 0.8, 1.0)


func style_ring(colour: Color, width_px: float) -> void:
	_ring = colour
	_ring_w = width_px


func show_entries(entries: Array, obstacles: Array = [], walls: Array = [], bounds: Rect2 = Rect2(),
		dashes: Array = [], dimmed: Array = []) -> void:
	_entries = cull(entries, _px, _font, _gauge, obstacles, _title_font, walls, bounds, dashes, dimmed)
	_rings.clear()
	for e: Dictionary in entries:
		if e.has("ring"):
			_rings.append([e["ring_at"], float(e["ring"])])
	queue_redraw()


## "Supplies 64%" for a per-mille gauge, "Morale 70" out of 100, else the
## whole figure grouped by thousands ("Stock 12,400").
static func caption_of(of: LedgerPicture.Gauge) -> String:
	var text := ""
	if of.most == 1000:
		@warning_ignore("integer_division")
		text = "%d%%" % (clampi(of.value, 0, 1000) / 10)
	else:
		text = UiPalette.format_int(of.value)
	return "%s %s" % [of.label, text]


## The share of the ring filled, 0..1 (0 for a gauge with no most).
static func fill_of(of: LedgerPicture.Gauge) -> float:
	return 0.0 if of.most <= 0 else clampf(float(of.value) / float(of.most), 0.0, 1.0)


## The gauges an entry carries under its name.
static func gauges_of(entry: Dictionary) -> Array[LedgerPicture.Gauge]:
	if entry.has("gauges"):
		return entry["gauges"]
	return []


## The width of a gauge row: each ring, its caption, and the air between.
static func gauge_row_w(gauges: Array[LedgerPicture.Gauge], gauge: Dictionary, font: Font = null) -> float:
	var cpx := float(gauge["caption_px"])
	var w := 0.0
	for i in gauges.size():
		var cap := caption_of(gauges[i])
		var cw := float(cap.length()) * cpx * 0.55
		if font != null:
			cw = font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, int(cpx)).x
		w += float(gauge["radius"]) * 2.0 + GAUGE_CAPTION_GAP + cw
		if i > 0:
			w += cpx * GAUGE_SPACING_EM
	return w


## Design px the gauge row adds under a name (0 without gauges).
static func gauge_row_h(gauges: Array[LedgerPicture.Gauge], gauge: Dictionary) -> float:
	if gauges.is_empty():
		return 0.0
	return float(gauge["gap"]) + maxf(float(gauge["radius"]) * 2.0 + float(gauge["width"]),
		float(gauge["caption_px"]))


## The font an entry draws in: its cluster's `title_font` when it carries
## `title: true` and one is set, else the body `font` — the one rule `cull`
## and `_draw` both call, so a title's measured box can never disagree with
## what is drawn in it.
static func _font_of(e: Dictionary, font: Font, title_font: Font) -> Font:
	return title_font if bool(e.get("title", false)) and title_font != null else font


## Keeps entries in order, dropping any whose box overlaps one already kept.
## An entry may carry `alt`, a second place (under its sphere): a name whose
## own place is taken stands there if that is clear, so a type in a close row
## keeps its name; or `beside` ([its star's centre, its screen radius]): then
## it stands round its own star in eight directions at RINGS distances,
## nearest first, so a name in a crowd
## stays attached to its star. A name with gauges carries them UNDER it.
## Inside `bounds` (when given) no box is clipped by the view's edge.
## The box is the text's measured width when a font is given, else
## estimated at 0.55 em a glyph (so the cull is testable without one),
## centred on the place, with a quarter em of air at each end. A
## `title: true` entry is measured in `title_font` (falling back to `font`),
## matching `_draw`.
## `obstacles` are the star discs: NO name is set on another star's disc (its
## own disc, from `beside`, it may touch). An entry with `keep: true` (the
## selected star, a hub: always named) whose places are all
## taken by names takes the least-covered place that is on no other star; a
## kept TITLE may cross a star when nothing else is clear. `dimmed` are the
## discs of the stars the selection leaves dark: they keep names off as the
## others do, but a `lit` name with no clear place crosses them (_over_dimmed).
## `walls` (the screen's top chrome) are never entered by anything.
## An entry with `first: true` (the selected star,
## put first by the view) becomes a wall once placed, so no later name touches
## its label; it only tries the nearest ring, crossing another star if needed;
## a `lit: true` entry prefers, within each ring, a place no planned link's
## dashes (`dashes`: screen segments [a, b]) cross; a `dim:
## true` (ghost) entry only tries its nearest ring and is dropped rather than
## moved further off. Over and under its star a name slides along the view's
## edge to stay inside `bounds` rather than leave its star.
static func cull(entries: Array, font_px: float, font: Font = null, gauge: Dictionary = DEFAULT_GAUGE,
		obstacles: Array = [], title_font: Font = null, walls: Array = [], bounds: Rect2 = Rect2(),
		dashes: Array = [], dimmed: Array = []) -> Array:
	var kept: Array = []
	var names: Array[Rect2] = []   # every box kept: never overlapped by an ordinary name
	var name_grid := {}            # the same boxes by DISC_CELL_PX cell (only speed: cover_in)
	var hard: Array[Rect2] = []    # the walls: never entered
	var discs: Array[Rect2] = []   # the stars: never under another star's name
	for w in walls:
		hard.append(w)
	for o in obstacles:
		discs.append(o)
	var bright := discs.duplicate()   # the stars even a lit name never crosses
	for o in dimmed:
		discs.append(o)
	var disc_grid := disc_grid_of(discs)
	var bright_grid := disc_grid_of(bright)
	for e: Dictionary in entries:
		var px := float(e.get("px", font_px))
		var entry_font := _font_of(e, font, title_font)
		var text := String(e["text"])
		var w := float(text.length()) * px * 0.55
		if entry_font != null:
			w = entry_font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
		var gauges := gauges_of(e)
		var extra_h := gauge_row_h(gauges, gauge)
		if not gauges.is_empty():
			w = maxf(w, gauge_row_w(gauges, gauge, font))
		var places := _places(e, w, px)
		var own := Rect2()
		if e.has("beside"):
			var c: Vector2 = e["beside"][0]
			var r := float(e["beside"][1])
			own = Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0)
		var boxes: Array[Rect2] = []
		for pl: Array in places:
			var at: Vector2 = pl[0]
			var up: bool = pl[1]  # a place over the sphere: the name is lifted over its gauges
			# the box the name is drawn in (_draw sets its baseline 0.35 em
			# below the place: capitals reach ~0.45 em above the place,
			# descenders ~0.6 em below), with a quarter em of air each side
			# so two names in a row never butt into one another and read as one
			var b := Rect2(at - Vector2(w * 0.5 + px * 0.25, px * 0.45 + (extra_h if up else 0.0)),
				Vector2(w + px * 0.5, px * 1.05 + extra_h))
			if bool(pl[3]) and bounds.has_area() and b.size.x <= bounds.size.x:
				# over or under its star: slide along the view's edge
				var dx := maxf(bounds.position.x - b.position.x, 0.0) - maxf(b.end.x - bounds.end.x, 0.0)
				b.position.x += dx
				pl[0] = at + Vector2(dx, 0.0)
			boxes.append(b)
		# the places in the order they are tried — no lambda here: the cull
		# runs once a camera move over every named star
		var dim := bool(e.get("dim", false))
		var first := bool(e.get("first", false))
		var order: Array[int] = []
		for k in boxes.size():
			if not (dim or first) or int(places[k][2]) == 0:
				order.append(k)
		if bool(e.get("lit", false)) and not dashes.is_empty():
			# by ring, a place no planned link's dashes cross first in each,
			# the list's own order within a key (a stable bucket sort)
			var key := PackedInt32Array()
			key.resize(boxes.size())
			var top := 0
			for k: int in order:
				key[k] = int(places[k][2]) * 2 + (1 if _crossed(boxes[k], dashes) else 0)
				top = maxi(top, key[k])
			var sorted: Array[int] = []
			for want in top + 1:
				for k: int in order:
					if key[k] == want:
						sorted.append(k)
			order = sorted
		var pick := -1
		var least := INF
		for k: int in order:
			if _meets(boxes[k], hard) or on_other_disc_in(boxes[k], discs, disc_grid, own):
				continue
			if bounds.has_area() and not bounds.encloses(boxes[k]):
				continue  # never clipped by the view's edge
			var cover := cover_in(boxes[k], names, name_grid)
			if cover <= 0.0:
				pick = k
				break
			if bool(e.get("keep", false)) and not bool(e.get("title", false)) and cover < least:
				least = cover
				pick = k
		if pick < 0 and bool(e.get("keep", false)) and bool(e.get("title", false)):
			for k: int in order:
				if not _meets(boxes[k], hard) and not _meets(boxes[k], names):
					pick = k
					break
		if pick < 0 and bool(e.get("first", false)):
			# the selected star is always named: ringed by stars on
			# every side, its name crosses the nearest rather than go unnamed
			for k: int in order:
				if not _meets(boxes[k], hard) and (not bounds.has_area() or bounds.encloses(boxes[k])):
					pick = k
					break
		if pick < 0 and bool(e.get("lit", false)):
			pick = _over_dimmed(boxes, places, order, hard, bounds, [bright, bright_grid], [names, name_grid], discs, own)
		if pick < 0:
			continue
		names.append(boxes[pick])
		grid_add(name_grid, boxes[pick], names.size() - 1)
		if bool(e.get("first", false)):
			hard.append(boxes[pick])  # no other name touches the selected label
		var put := e.duplicate()
		# the gauge row always sits UNDER its name, tight to it: a name over its
		# star is lifted by the row's height,
		# so the row lies between the name and the star
		put["at"] = (places[pick][0] as Vector2) - Vector2(0.0, extra_h if bool(places[pick][1]) else 0.0)
		put["gauges_up"] = false
		kept.append(put)
	return kept


## The place of a lit name that no clear place takes: of the ring nearest its star that has one, the place
## that covers least of the dimmed stars, and none of the `bright` ones, the `names` kept or the walls; -1 when
## there is none. `boxes` are those of `places`, tried in `order`, ring by ring. `bright` and `names` are each [the boxes, their grid].
static func _over_dimmed(boxes: Array[Rect2], places: Array, order: Array[int], hard: Array[Rect2],
		bounds: Rect2, bright: Array, names: Array, discs: Array[Rect2], own: Rect2) -> int:
	var pick := -1
	var least := INF
	for k: int in order:
		if pick >= 0 and int(places[k][2]) > int(places[pick][2]):
			break
		if _meets(boxes[k], hard) or on_other_disc_in(boxes[k], bright[0], bright[1], own):
			continue
		if (bounds.has_area() and not bounds.encloses(boxes[k])) or cover_in(boxes[k], names[0], names[1]) > 0.0:
			continue
		var cover := covered_area(boxes[k], discs)
		if cover < least:
			least = cover
			pick = k
	return pick


## Where an entry's name may stand, in order, each [place, over the star,
## its ring (0 nearest), over or under it (it may slide along the edge)]:
## round its `beside` star in eight directions — over, under, level right and
## left, the four corners — at a name's gap from the disc and then RINGS-1
## more distances RING_STEP_EM apart, nearest first, then its own place and
## its `alt`; an entry with no `beside` (a title) at
## its own place, then its `alt`.
static func _places(e: Dictionary, w: float, px: float) -> Array:
	if not e.has("beside"):
		var own: Array = [[e["at"], true, 0, false]]
		if e.has("alt"):
			own.append([e["alt"], false, 0, false])
		return own
	# round its own star, nearest ring first (the
	# name sits by its star): over, under, level right and left, the corners
	var out: Array = []
	var c: Vector2 = e["beside"][0]
	var r := float(e["beside"][1])
	var gap := px * 0.35
	for ring in RINGS:
		var far := float(ring) * px * RING_STEP_EM
		for d: Vector2 in [Vector2(0, -1), Vector2(0, 1), Vector2(1, 0), Vector2(-1, 0), Vector2(1, -1),
				Vector2(-1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var x := c.x + d.x * (r + gap + far + w * 0.5)
			var y := c.y
			if d.y < 0.0:
				y = c.y - (r + gap + far) - px * 0.6
			elif d.y > 0.0:
				y = c.y + (r + gap + far) + px * 0.45
			out.append([Vector2(x, y), d.y < 0.0, ring, d.x == 0.0])
	# then its own place and its `alt`, the view's lifted places over and
	# under it, last
	out.append([e["at"], true, RINGS, true])
	if e.has("alt"):
		out.append([e["alt"], false, RINGS, true])
	return out


## Whether any of `dashes` (screen segments [a, b]) crosses `box`.
static func _crossed(box: Rect2, dashes: Array) -> bool:
	var corners := [box.position, Vector2(box.end.x, box.position.y), box.end, Vector2(box.position.x, box.end.y)]
	for seg: Array in dashes:
		var a: Vector2 = seg[0]
		var b: Vector2 = seg[1]
		# a segment whose own box misses `box` neither ends in it nor crosses
		# an edge of it (this spares most places the edge tests)
		if not Rect2(a, Vector2.ZERO).expand(b).intersects(box, true):
			continue
		if box.has_point(a) or box.has_point(b):
			return true
		for i in 4:
			if Geometry2D.segment_intersects_segment(a, b, corners[i], corners[(i + 1) % 4]) != null:
				return true
	return false


## The discs by the DISC_CELL_PX cells they touch: cell -> their indices
## (with every star open, testing every place against every disc costs
## ~12 ms a camera move).
static func disc_grid_of(discs: Array[Rect2]) -> Dictionary:
	var grid := {}
	for i in discs.size():
		grid_add(grid, discs[i], i)
	return grid


## Files box `i` under every DISC_CELL_PX cell it touches.
static func grid_add(grid: Dictionary, box: Rect2, i: int) -> void:
	var lo := Vector2i((box.position / DISC_CELL_PX).floor())
	var hi := Vector2i((box.end / DISC_CELL_PX).floor())
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var key := Vector2i(x, y)
			if grid.has(key):
				(grid[key] as Array).append(i)
			else:
				grid[key] = [i]


## covered_area through the grid: the kept names in the cells `box` touches, each
## once, summed in the order they were kept — the scan's own sum.
static func cover_in(box: Rect2, others: Array[Rect2], grid: Dictionary) -> float:
	var lo := Vector2i((box.position / DISC_CELL_PX).floor())
	var hi := Vector2i((box.end / DISC_CELL_PX).floor())
	var near := {}
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var got: Variant = grid.get(Vector2i(x, y))
			if got == null:
				continue
			for i: int in got as Array:
				near[i] = true
	if near.is_empty():
		return 0.0
	var ids: Array = near.keys()
	ids.sort()
	var area := 0.0
	for i: int in ids:
		var o := others[i]
		if o.intersects(box):
			area += o.intersection(box).get_area()
	return area


## on_other_disc through the grid: only the discs in the cells `box` touches.
static func on_other_disc_in(box: Rect2, discs: Array[Rect2], grid: Dictionary, own: Rect2) -> bool:
	var lo := Vector2i((box.position / DISC_CELL_PX).floor())
	var hi := Vector2i((box.end / DISC_CELL_PX).floor())
	for y in range(lo.y, hi.y + 1):
		for x in range(lo.x, hi.x + 1):
			var near: Variant = grid.get(Vector2i(x, y))
			if near == null:
				continue
			for i: int in near as Array:
				var d := discs[i]
				if d.intersects(box) and not d.is_equal_approx(own):
					return true
	return false


## Whether `box` lies on any disc but the entry's own.
static func on_other_disc(box: Rect2, discs: Array[Rect2], own: Rect2) -> bool:
	for d in discs:
		if d.intersects(box) and not d.is_equal_approx(own):
			return true
	return false


## The area of `box` the kept names cover.
static func covered_area(box: Rect2, others: Array[Rect2]) -> float:
	var area := 0.0
	for o in others:
		if o.intersects(box):
			area += o.intersection(box).get_area()
	return area


static func _meets(box: Rect2, others: Array[Rect2]) -> bool:
	for o in others:
		if o.intersects(box):
			return true
	return false


func _draw() -> void:
	for r: Array in _rings:
		draw_arc(r[0], r[1], 0.0, TAU, 48, _ring, _ring_w, true)
	if _font == null:
		return
	for e: Dictionary in _entries:
		var px := float(e.get("px", _px))
		var font := _font_of(e, _font, _title_font)
		var ink: Color = e.get("ink", _ink if bool(e["strong"]) else Color(_ink, 0.8))
		var text := String(e["text"])
		var w := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px)).x
		var at := (e["at"] as Vector2) - Vector2(w * 0.5, -px * 0.35)
		var fade := fade_of(ink)
		for pass_: Array in halo_passes():
			var halo: Color = pass_[1]
			DrawText.halo(self, font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px), int(pass_[0]),
				Color(halo, halo.a * fade))
		DrawText.line(self, font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, int(px), ink)
		var gauges := gauges_of(e)
		if not gauges.is_empty():
			var row_h := gauge_row_h(gauges, _gauge)
			var top := (e["at"] as Vector2) + Vector2(0, px * 0.6 + float(_gauge["gap"]))
			if bool(e.get("gauges_up", false)):
				top = (e["at"] as Vector2) - Vector2(0, px * 0.45 + row_h)
			_draw_gauges(gauges, top, fade)


## One row of ring gauges centred under a name, `top` its top centre: each a
## dark track ring with its share filled clockwise from twelve o'clock, then
## its caption in the name's ink over the same halo.
## `fade` (0..1) dims the whole row with its star's name (a ghosted star's gauge stood at full ink).
func _draw_gauges(gauges: Array[LedgerPicture.Gauge], top: Vector2, fade: float = 1.0) -> void:
	var r := float(_gauge["radius"])
	var width := float(_gauge["width"])
	var cpx := int(_gauge["caption_px"])
	var row_h := gauge_row_h(gauges, _gauge) - float(_gauge["gap"])
	var x := top.x - gauge_row_w(gauges, _gauge, _font) * 0.5
	var cy := top.y + row_h * 0.5
	for i in gauges.size():
		var p := gauges[i]
		if i > 0:
			x += float(cpx) * GAUGE_SPACING_EM
		var c := Vector2(x + r, cy)
		draw_arc(c, r + width * 0.5 + 1.0, 0.0, TAU, 32, Color(_halo, _halo.a * fade), 1.5, true)
		draw_arc(c, r, 0.0, TAU, 32, Color(_track, _track.a * fade), width, true)
		var f := fill_of(p)
		if f > 0.0:
			draw_arc(c, r, -PI * 0.5, -PI * 0.5 + TAU * f, maxi(4, int(32.0 * f)), Color(_fill, _fill.a * fade), width, true)
		x += r * 2.0 + GAUGE_CAPTION_GAP
		var cap := caption_of(p)
		var base := Vector2(x, cy + float(cpx) * 0.35)
		DrawText.halo(self, _font, base, cap, HORIZONTAL_ALIGNMENT_LEFT, -1, cpx, maxi(_halo_px - 1, 1), Color(_halo, _halo.a * fade))
		DrawText.line(self, _font, base, cap, HORIZONTAL_ALIGNMENT_LEFT, -1, cpx, Color(_ink, 0.9 * fade))
		x += _font.get_string_size(cap, HORIZONTAL_ALIGNMENT_LEFT, -1, cpx).x
