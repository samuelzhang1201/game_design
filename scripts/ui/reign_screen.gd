@abstract
class_name ReignScreen
extends Control
## A screen shown during a reign, with the map in the middle, the facts on the
## left and the council on the right: the court (`CourtScreen`) and the
## conversation stage (`ConversationScene`). The shell reaches either through
## this type (`GameShell.reign_screen`); each screen keeps its own layout.

## This view's session: the nearest provider above it, found once as the view
## enters the tree (Session.of). A node used before it enters is handed it.
var session: Session

## The 3D map in the middle (MapScreen.attach, in each screen's _ready).
var _map3d: Map3DView
## The ground's theme and the MILITARY counters, kept for a view made later.
var _map3d_theme := ""
var _map3d_military := false
## The realm's host, in the left column while it is open.
var _military: MilitaryPanel
## Whether the host holds the left column.
var _military_view := false


func _enter_tree() -> void:
	session = Session.of(self)


## Which panel holds the left column, decided again after any of them changes.
@abstract func _refresh_left() -> void

## The map panel's own Control: the shell centres dialogs over it.
@abstract func map_panel() -> PanelContainer

## The left column (the FACTS column, invariant 10): the WAR ROOM widens over it.
@abstract func left_column() -> PanelContainer

@abstract func top_bar() -> TopBar

## The card of whatever was clicked on the map, in the left column.
@abstract func detail_panel() -> MapDetailPanel

## The council opened with `text` in its order box, not sent (a card's ASK, the LEDGER's too).
@abstract func ask_about(text: String) -> void

## The box the player writes his orders in.
@abstract func text_box() -> LineEdit

## The handle on the right edge that opens the council.
@abstract func council_handle() -> Button

## When the player was last told what came of his words or his answer, ms; -1 for never on this screen.
var _told_ms := -1

## Whether the player is writing, waits for the answer, or has only just been given one
## (`ui_answer_read_s`): the main story's event leaves him the screen until then.
func is_occupied() -> bool:
	var box := text_box()
	return not box.editable or (box.has_focus() and box.text != "") \
		or (_told_ms >= 0 and Time.get_ticks_msec() - _told_ms < session.kernel.data.bal("ui_answer_read_s") * 1000.0)


## What stands over or beside the map, in global rects: the top bar, the council's
## handle, the open left column, and what the right one has taken from the map. A march's confirm keeps off them.
func map_furniture() -> Array[Rect2]:
	var out: Array[Rect2] = [top_bar().get_global_rect()]
	for c: Control in [council_handle(), left_column()]:
		if c != null and c.is_visible_in_tree():
			out.append(c.get_global_rect())
	var window := get_viewport_rect()
	var map_end := map_panel().get_global_rect().end.x
	if map_end < window.end.x:
		out.append(Rect2(map_end, 0.0, window.end.x - map_end, window.size.y))
	return out


## The host in the left column (opened from a regiment's
## card, closed by its own ×; the regiments are always on the map).
func set_military_view(on: bool) -> void:
	_military_view = on
	if on:
		_military.refresh()
	_refresh_left()

func military_panel() -> MilitaryPanel:
	return _military

## The map shown or put away (GameShell.sync_map_view): it loads the built world the first
## time it is shown, and shows the notice naming build_pack.sh without one.
func set_map3d_view(on: bool) -> void:
	if on:
		_map3d.activate()
		_map3d.set_manor_theme(_map3d_theme)
		_map3d.set_military(_map3d_military)
	else:
		_map3d.deactivate()

## The theme on the 3D ground ("", "manors" or "heights") and the MILITARY
## counters; kept for a view made later.
func set_map3d_theme(theme_name: String, military := false) -> void:
	_map3d_theme = theme_name
	_map3d_military = military
	if _map3d != null:
		_map3d.set_manor_theme(theme_name)
		_map3d.set_military(military)

## The 3D view, or null until the screen has made it.
func map3d_view() -> Map3DView:
	return _map3d
