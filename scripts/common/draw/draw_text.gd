class_name DrawText
extends RefCounted
## The one way a view draws text itself (I18N.md §8): every `draw_string`,
## `draw_string_outline`, `draw_char` and a font's own draw go through here, so
## the language guard (`test_marked_language`) can read what was drawn, as it
## reads a control's text. `test_drawn_text` refuses a draw of text anywhere else
## under `scripts/`.
##
## The arguments after the canvas item (or the font and its canvas RID) are the
## engine call's own, in its order. A label laid out glyph by glyph (lettering on
## a curve) also passes its whole word to `note`, so the guard reads the word,
## not its letters.

## While true, every drawn string is kept in `heard` (tests only; the game never
## sets it).
static var listening := false
## The strings drawn while `listening`, as keys.
static var heard: Dictionary = {}
## Where on its canvas item each of them was last drawn: text -> [the item, its Rect2]
## (`line` only; tools/screens/screen_measure.gd reads it).
static var places: Dictionary = {}


static func line(ci: CanvasItem, font: Font, pos: Vector2, text: String,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0, size: int = 16,
		color: Color = Color.WHITE, justification: int = 3) -> void:
	note(text)
	if listening:
		var of := font.get_string_size(text, align, width, size)
		var left := pos.x if width < 0.0 or align == HORIZONTAL_ALIGNMENT_LEFT or align == HORIZONTAL_ALIGNMENT_FILL \
			else pos.x + (width - of.x) * (0.5 if align == HORIZONTAL_ALIGNMENT_CENTER else 1.0)
		places[text] = [ci, Rect2(left, pos.y - font.get_ascent(size), of.x, of.y)]
	ci.draw_string(font, pos, text, align, width, size, color, justification)


static func halo(ci: CanvasItem, font: Font, pos: Vector2, text: String,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0, size: int = 16,
		outline: int = 1, color: Color = Color.WHITE, justification: int = 3) -> void:
	note(text)
	ci.draw_string_outline(font, pos, text, align, width, size, outline, color, justification)


static func glyph(ci: CanvasItem, font: Font, pos: Vector2, ch: String, size: int = 16,
		color: Color = Color.WHITE) -> void:
	ci.draw_char(font, pos, ch, size, color)


static func glyph_halo(ci: CanvasItem, font: Font, pos: Vector2, ch: String, size: int = 16,
		outline: int = -1, color: Color = Color.WHITE) -> void:
	ci.draw_char_outline(font, pos, ch, size, outline, color)


## `font` drawn straight onto a canvas item's RID (Font.draw_string).
static func on_item(font: Font, item: RID, pos: Vector2, text: String,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0, size: int = 16,
		color: Color = Color.WHITE, justification: int = 3) -> void:
	note(text)
	font.draw_string(item, pos, text, align, width, size, color, justification)


static func halo_on_item(font: Font, item: RID, pos: Vector2, text: String,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT, width: float = -1.0, size: int = 16,
		outline: int = 1, color: Color = Color.WHITE, justification: int = 3) -> void:
	note(text)
	font.draw_string_outline(item, pos, text, align, width, size, outline, color, justification)


## Keeps `text` for the guard while it listens (a label drawn glyph by glyph passes its word).
static func note(text: String) -> void:
	if listening:
		heard[text] = true
