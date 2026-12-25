class_name CharacterPortrait
extends Control
## One character's visual as a self-contained scene, so art can be replaced
## per character in the editor without touching any screen.
##
## HOW TO SWAP IN YOUR OWN ART (e.g. a Sprite2D):
##   1. Open this character's scene in scenes/characters/ (e.g. char_marshal.tscn).
##   2. Add your art as a child node named exactly "CustomArt" (Sprite2D,
##      AnimatedSprite2D, TextureRect - anything).
##   3. Done. When a "CustomArt" node exists, this script skips building the
##      default chip visual and only maintains the opinion badge and
##      tooltip. Remember Sprite2D positions from its center: place it at
##      (48, 48) to sit inside the 96x96 portrait box.
##
## CHIP ART: assets/2D/portraits/cast/<id>.png are 96x96 chips, installed from the
## library's K- renders by assets/imagegen/install_map_art.py cast. Roles
## without art fall back to a seat-colored initial.
##
## Instantiate via CharacterPortrait.instantiate_for(id) - it picks the
## character's own scene when one exists, else the base scene.
##
## FULL-BODY ART: drop a real-alpha PNG at assets/2D/portraits/cast/full/<id>.png
## (tools/art/clean_portrait_art.py turns raw exports into one) and the talk
## sheet stands that figure up (TalkPose). The chip above is what the
## occupants' row and the council seal show.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

const PORTRAIT_SIZE := Vector2(96, 96)
const SCENE_DIR := "res://scenes/characters/"
const BASE_SCENE := SCENE_DIR + "character_portrait.tscn"
const PNG_DIR := "res://assets/2D/portraits/cast/"
const FULL_PNG_DIR := "res://assets/2D/portraits/cast/full/"

const SEAT_COLORS := {
	"chancellor": Color("4a6fa5"), "marshal": Color("a54a4a"),
	"steward": Color("4aa571"), "spymaster": Color("6b4aa5"),
	"chaplain": Color("a58c4a"), "chief_justice": Color("4aa5a0"),
	"master_of_works": Color("8c8c8c"), "admiral": Color("2f5f8f"),
	"court_physician": Color("a54a8c"),
}
const DEFAULT_SEAT_COLOR := Color("555555")

@export var character_id: String = ""
@export var show_badge: bool = true

func _enter_tree() -> void:
	session = Session.of(self)


static func instantiate_for(id: String, with_badge: bool = true) -> CharacterPortrait:
	var path := SCENE_DIR + id + ".tscn"
	if not ResourceLoader.exists(path):
		path = BASE_SCENE
	var portrait: CharacterPortrait = load(path).instantiate()
	portrait.character_id = id
	portrait.show_badge = with_badge
	return portrait

func _ready() -> void:
	custom_minimum_size = PORTRAIT_SIZE
	refresh()

func refresh() -> void:
	_clear_generated()
	if not has_node("CustomArt"):
		_build_default_visual()
	_build_badge_and_tooltip()

func _clear_generated() -> void:
	for child in get_children():
		if child.name.begins_with("Gen_"):
			child.queue_free()

func _character() -> Character:
	if session.kernel.state != null and session.kernel.state.characters.has(character_id):
		return session.kernel.state.characters[character_id]
	return null

func _seat_color() -> Color:
	var c := _character()
	if c != null:
		return SEAT_COLORS.get(c.seat, DEFAULT_SEAT_COLOR)
	return DEFAULT_SEAT_COLOR

func _display_name() -> String:
	var c := _character()
	if c != null:
		return Words.person_name(session.kernel.data, session.kernel.state, c.id) if session != null else c.display_name
	return character_id.capitalize()

func _build_default_visual() -> void:
	var tex := texture_for(character_id)
	if tex != null:
		var pic := TextureRect.new()
		pic.name = "Gen_Texture"
		pic.texture = tex
		pic.set_anchors_preset(Control.PRESET_FULL_RECT)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_SCALE
		pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		add_child(pic)
	else:
		var bg := ColorRect.new()
		bg.name = "Gen_Fallback"
		bg.color = _seat_color()
		bg.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(bg)
		var initial := Label.new()
		initial.name = "Gen_Initial"
		initial.text = _display_name().left(1).to_upper()
		initial.set_anchors_preset(Control.PRESET_FULL_RECT)
		initial.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		initial.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		add_child(initial)

func _build_badge_and_tooltip() -> void:
	var c := _character()
	if c == null:
		tooltip_text = _display_name()
		return
	if show_badge:
		var badge := Label.new()
		badge.name = "Gen_Badge"
		badge.text = str(c.opinion)
		badge.add_theme_font_size_override("font_size", 24)
		badge.add_theme_color_override("font_color",
			UiPalette.good_color() if c.opinion >= 0 else UiPalette.bad_color())
		badge.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
		badge.grow_horizontal = Control.GROW_DIRECTION_BEGIN
		badge.grow_vertical = Control.GROW_DIRECTION_BEGIN
		add_child(badge)
	tooltip_text = _display_name() + opinion_summary(c, session.kernel.data, session.kernel.state) if session != null else _display_name()

## The last `count` opinion changes with their reasons, newest last, one per
## line and each on a leading newline — the readable causality of invariant 4,
## shared by the chip's tooltip and the audience window's opinion value.
static func opinion_summary(c: Character, data: DataRepository, state: GameState, count: int = 5) -> String:
	var recent := ""
	var entries := c.opinion_log
	for i in range(maxi(0, entries.size() - count), entries.size()):
		recent += "\n%+d %s" % [int(entries[i].delta), Words.text(data, state, entries[i].reason)]
	return recent

## Loads a portrait PNG, cached per path. Null when no PNG exists for the id.
static func texture_for(id: String) -> Texture2D:
	return _load_png(PNG_DIR + id + ".png")

## Full-body art for the conversation stage (assets/2D/portraits/cast/full/<id>.png,
## produced by tools/art/clean_portrait_art.py). Null when the character has none.
static func full_texture_for(id: String) -> Texture2D:
	return _load_png(FULL_PNG_DIR + id + ".png")

static func _load_png(path: String) -> Texture2D:
	return UiPalette.load_art(path)
