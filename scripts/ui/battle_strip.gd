class_name BattleStrip
extends Control
## The battles over the map: one slip of paper for each battle the crown knows, at the map's top
## edge, which turns the camera to it. While the player reviews a deployment, a button beside the
## slips leads back to the notice. ShellBattles hands it the battles and places it.

## A slip was pressed: turn the camera to that battle.
signal battle_chosen(id: int)
## The deployment is reviewed: back to the notice that asked.
signal notice_requested

## The clear room the slips keep from the map's sides (the compass, the council's seal) and its top, design px.
@export var side_px := 258.0
@export var top_px := 14.0

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session
## The battles shown, as BattlePresentation.map_snapshot's `fields` rows.
var __fields: Array = []


func _enter_tree() -> void:
	session = Session.of(self)


## The look is scenes/hud/battle_strip.tscn; a battle's slip is a copy of its hidden %Entry.
func _ready() -> void:
	%Back.pressed.connect(func() -> void: notice_requested.emit())


## A language change words this again: Godot tells every node in the tree
## (a node not ready yet words itself as it is built).
func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		__fill()


## One slip for each battle of `fields`, the oldest first.
func show_fields(fields: Array) -> void:
	if fields == __fields:
		return
	__fields = fields.duplicate(true)
	__fields.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["id"]) < int(b["id"]))
	__fill()


func __fill() -> void:
	for slip: Button in slips():
		%Row.remove_child(slip)
		slip.queue_free()
	for row: Dictionary in __fields:
		var slip := %Entry.duplicate() as Button
		slip.unique_name_in_owner = false
		slip.name = "Battle%d" % int(row["id"])
		slip.text = Words.say(session.kernel.data, session.kernel.state, "ui.battle.field_at", {"place": row["place"]})
		slip.visible = true
		slip.pressed.connect(func() -> void: battle_chosen.emit(int(row["id"])))
		%Row.add_child(slip)
	%Row.move_child(%Back, -1)


## The slips standing now.
func slips() -> Array[Button]:
	var out: Array[Button] = []
	for child: Node in %Row.get_children():
		if child != %Entry and child != %Back:
			out.append(child as Button)
	return out


## Whether a deployment is under review: the way back to its notice stands while it is.
func review(on: bool) -> void:
	%Back.visible = on


## Along the top edge of the map, in global coordinates, clear of the compass and the council's seal.
func place_over(map_rect: Rect2) -> void:
	%Row.position = map_rect.position - global_position + Vector2(side_px, top_px)
	%Row.size = Vector2(map_rect.size.x - 2.0 * side_px, 0.0)
