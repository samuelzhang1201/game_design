class_name LocationView
extends Control
## One location's visual as a self-contained scene (each location is a
## scene), mirroring CharacterPortrait's pattern so art
## can be dropped in per location without touching any screen:
##   1. Open the location's scene in scenes/locations/ (e.g. war_room.tscn).
##   2. Add your art as a child node named exactly "CustomArt".
##   3. Done — the default kind-colored banner is skipped.
## Instantiate via LocationView.instantiate_for(code) — it picks the
## location's own scene when one exists, else the base scene.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

const VIEW_SIZE := Vector2(256, 52)
const SCENE_DIR := "res://scenes/locations/"
const BASE_SCENE := SCENE_DIR + "base_location.tscn"

## Banner tint per location kind (data/story/locations.csv `kind`). Dark tints for
## the dark theme: the name is drawn in the gold accent.
## The same tint washes the character record's backdrop (AudienceBackdrop).
const KIND_COLORS := {
	"court": Color("4a3a22"), "martial": Color("4a2622"),
	"home": Color("372c4a"), "private": Color("22324a"),
	"city": Color("25402a"), "field": Color("423c24"),
}
const KIND_FALLBACK := Color("2d251d")

@export var location_code: String = ""

## The height this view actually got — the design height, or the slot's when
## the slot is smaller. The generated banner sizes its label to it.
var _band := VIEW_SIZE.y

func _enter_tree() -> void:
	session = Session.of(self)


static func instantiate_for(code: String) -> LocationView:
	var path := SCENE_DIR + code + ".tscn"
	if not ResourceLoader.exists(path):
		path = BASE_SCENE
	var view: LocationView = load(path).instantiate()
	view.location_code = code
	return view

func _ready() -> void:
	# The slot decides how much room there is. The conversation column gives
	# this a thin strip (128x30) and clips it, so a view that kept the full
	# design size would have its name label cut off.
	# Take the slot's own minimum when it has one, and fill it.
	custom_minimum_size = VIEW_SIZE
	_band = VIEW_SIZE.y
	var slot := get_parent() as Control
	if slot != null and slot.custom_minimum_size.y > 0.0:
		custom_minimum_size = Vector2.ZERO
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_band = slot.custom_minimum_size.y
	refresh()

## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		reword()

## The generated banner's name and the place's note in the current language; a
## place with art of its own has neither.
func reword() -> void:
	var label := get_node_or_null("Gen_Label") as Label
	if label == null:
		return
	var row := data_row()
	label.text = Words.data_line(session.kernel.data, row, "label") if not row.is_empty() else location_code.capitalize()
	tooltip_text = Words.data_line(session.kernel.data, row, "notes") if not row.is_empty() else ""

func refresh() -> void:
	for child in get_children():
		if child.name.begins_with("Gen_"):
			child.queue_free()
	if has_node("CustomArt"):
		return
	var row := data_row()
	var banner := ColorRect.new()
	banner.name = "Gen_Banner"
	banner.color = KIND_COLORS.get(String(row.get("kind", "")), KIND_FALLBACK)
	banner.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(banner)
	var label := Label.new()
	label.name = "Gen_Label"
	label.set_anchors_preset(Control.PRESET_FULL_RECT)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	# A thin strip cannot carry the full header size; the label follows the
	# banner's own height so the name fits whatever room the slot gave.
	UiPalette.style_header(label, 16 if _band >= 40.0 else 12)
	add_child(label)
	reword()

func data_row() -> Dictionary:
	if session.kernel.data != null:
		return LocationSystem.location(session.kernel.data, location_code)
	return {}
