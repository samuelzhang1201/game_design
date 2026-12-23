@tool
class_name Map3DMilitaryLegend
extends Control
## The authored scroll viewport owns placement; shared symbol data owns every key.

## The rows that name no arm, each with a line of its own; an arm's row is the arm's own name.
const OWN_LINES := {
	"royal": "ui.map.legend_row.royal", "unknown": "ui.map.legend_row.unknown", "own": "ui.map.legend_row.own",
	"hostile": "ui.map.legend_row.hostile", "ghost": "ui.map.legend_row.ghost",
}

@export var symbols: Map3DUnitSymbols
@export var row_size := Vector2.ZERO
@export var icon_size := Vector2.ZERO
@export var text_offset := Vector2.ZERO
@export var panel: StyleBox
@export var text_ink := Color()
## The small tab the legend is folded to; a click on it unfolds the legend.
@export var tab: Button


func _ready() -> void:
	if tab != null and not Engine.is_editor_hint():
		tab.toggled.connect(func(_open: bool) -> void: _fold())


func apply_mode(on: bool, military: bool) -> void:
	visible = on and military and symbols != null
	if tab != null: tab.visible = visible
	_fold()
	queue_redraw()


## A row's words in the current language.
static func label_of(key: String) -> String:
	return Words.say(null, null, String(OWN_LINES.get(key, "map.unit_type.%s.label" % key)))


func _fold() -> void:
	var scroll := get_parent() as ScrollContainer
	if scroll != null: scroll.visible = visible and (tab == null or tab.button_pressed)


func _draw() -> void:
	if symbols == null: return
	custom_minimum_size = Vector2(row_size.x, row_size.y * symbols.legend_keys.size())
	if panel != null: draw_style_box(panel, Rect2(Vector2.ZERO, size))
	for i: int in symbols.legend_keys.size():
		var key := symbols.legend_keys[i]
		var top := Vector2(0.0, row_size.y * i)
		var rect := Rect2(top + Vector2((text_offset.x - icon_size.x) * 0.5, (row_size.y - icon_size.y) * 0.5), icon_size)
		symbols.draw_symbol(self, rect, "infantry" if key == "royal" else (key if symbols.glyphs.has(key) else ""), key if symbols.frames.has(key) else "own", key == "royal")
		if symbols.font != null:
			DrawText.line(self, symbols.font, top + text_offset, label_of(key), HORIZONTAL_ALIGNMENT_LEFT, -1, symbols.font_px, text_ink)
