class_name MapLettering
extends RefCounted
## Kingdom names set like printed map lettering, for the 3D map's HUD
## (Map3DHudLabels): blackletter in the name's own case
## (UiPalette.map_label_font), map_label_tracking between the glyphs, in the
## coast ink at map_label_alpha.
##
## The engine cuts a font's letters and their halo once a size, some milliseconds for the names of the
## map. A name that grows with the ground would ask for another size in every frame of a zoom, so it is
## cut in the next larger of a few sizes (cut_px) and drawn that much smaller.

## Each of those sizes is this much larger than the one before it.
const CUT_STEP := 1.15


## The size a name `px` tall is cut in, of the sizes that begin at `least_px`.
static func cut_px(px: float, least_px: float) -> int:
	return ceili(least_px * pow(CUT_STEP, ceilf(log(maxf(px / least_px, 1.0)) / log(CUT_STEP) - 0.001)))


## The sizes the names between `least_px` and `most_px` tall are cut in.
static func cuts(least_px: float, most_px: float) -> PackedInt32Array:
	var out := PackedInt32Array()
	var px := least_px
	while out.is_empty() or out[-1] < cut_px(most_px, least_px):
		out.append(cut_px(px, least_px))
		px *= CUT_STEP
	return out


## Parchment, its alpha the row's own (terrain_palette map_label_ink, #rrggbbaa).
static func ink(repo: DataRepository) -> Color:
	return TerrainPaint.palette_color(repo, "map_label_ink", TerrainPaint.FALLBACK)


## The dark halo that lifts the name off the 3D map's ground, its alpha the
## row's own (terrain_palette map_label_halo).
static func halo(repo: DataRepository) -> Color:
	return TerrainPaint.palette_color(repo, "map_label_halo", TerrainPaint.FALLBACK)


## A drawn string has no letter-spacing, and tracking is most of what makes a
## label read as engraved rather than typed — so the glyphs are placed one at
## a time with the extra advance added between them.
static func draw_tracked(ci: CanvasItem, font: Font, text: String, origin: Vector2,
		font_px: int, tracking: float, color: Color, halo_color := Color(0, 0, 0, 0),
		halo_px := 0) -> void:
	var pen := origin
	DrawText.note(text)  # the guard reads the word, not its letters
	for i in text.length():
		var ch := text.substr(i, 1)
		if halo_color.a > 0.0 and halo_px > 0:
			DrawText.halo_on_item(font, ci.get_canvas_item(), pen, ch, HORIZONTAL_ALIGNMENT_LEFT,
				-1.0, font_px, halo_px, halo_color)
		DrawText.on_item(font, ci.get_canvas_item(), pen, ch, HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, font_px, color)
		pen.x += font.get_string_size(ch, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_px).x \
			+ tracking


static func tracked_width(font: Font, text: String, font_px: int, tracking: float) -> float:
	if text.is_empty():
		return 0.0
	var w := 0.0
	for i in text.length():
		w += font.get_string_size(text.substr(i, 1), HORIZONTAL_ALIGNMENT_LEFT,
			-1.0, font_px).x + tracking
	return w - tracking


## Letter `text` centred on `at` (its x the word's middle, its y the anchor)
## at `px`, its ink and halo at `fade` of their alpha, unless its box misses
## `frame`; its letters are cut `cut` tall (cut_px), or with 0 as tall as they are drawn. Returns
## whether it was drawn.
static func draw_centred(ci: CanvasItem, repo: DataRepository, font: Font, text: String,
		at: Vector2, px: float, frame: Rect2, fade := 1.0, cut := 0) -> bool:
	var box := box_centred(repo, font, text, at, px, cut)
	if not frame.intersects(box):
		return false
	var font_px := cut if cut > 0 else int(px)
	var shrunk := px / cut if cut > 0 else 1.0
	var ink_c := ink(repo)
	var halo_c := halo(repo)
	ink_c.a *= fade
	halo_c.a *= fade
	ci.draw_set_transform(box.position + Vector2(0, px), 0.0, Vector2.ONE * shrunk)
	draw_tracked(ci, font, text, Vector2.ZERO, font_px, px / shrunk * repo.bal("map_label_tracking"), ink_c, halo_c,
		int(round(px / shrunk * repo.bal("map_label_halo_frac"))))
	ci.draw_set_transform(Vector2.ZERO)
	return true


## The box draw_centred letters `text` in: its width, from a cap height above
## the baseline to below the descenders.
static func box_centred(repo: DataRepository, font: Font, text: String, at: Vector2, px: float, cut := 0) -> Rect2:
	var shrunk := px / cut if cut > 0 else 1.0
	var width := tracked_width(font, text, cut if cut > 0 else int(px), px / shrunk * repo.bal("map_label_tracking")) * shrunk
	var origin := at - Vector2(width * 0.5, -px * 0.35)
	return Rect2(origin - Vector2(0, px), Vector2(width, px * 1.4))
