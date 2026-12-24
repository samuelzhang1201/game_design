class_name ScreenLayout
extends RefCounted
## The gameplay screens' shared frame: a left
## column laid over the map while something is chosen, the map filling the middle, and ONE right slot
## that is empty by default — the council column takes it when the player
## enters the council (the ENTER THE COUNCIL handle on the right edge) — and
## the map widens to the edge when the slot is empty.
##
## The columns divide by kind: the left column is
## the FACTS column (the realm dashboard, the dossier on the stage, the
## hovered country, the host, the fact card of a clicked map element) and
## the right slot is PEOPLE AND TALK. Each screen orders its own left column
## (_refresh_left); this only places the two of them. LEFT_WIDTH is fixed,
## so what goes in the column wraps and scrolls rather than widening it.
##
## Everything is placed in the 1280x720 design viewport. The scenes carry the
## layout and call `open_right` whenever the slot changes. Stateless.

const LEFT_WIDTH := 240.0

## A screen whose layout is AUTHORED in its scene (the
## editor's layout is the game's): the columns, the map, the seal and the
## right slot keep the places the scene gives them, and opening the slot only
## brings the map's right edge in to `gap` short of the panel's left edge;
## `closed_right` is the map's own offset_right from the scene.
static func open_right(map: Control, closed_right: float, panel: Control, gap_px: float,
		open: bool) -> void:
	map.offset_right = panel.offset_left - gap_px if open else closed_right

## `column` moved along to `x`. Its offsets move, not its position: a position is written with the size
## of the moment, and while a card's text is being laid out that is thousands of px high and stays.
static func __put_at_x(x: float, column: Control) -> void:
	var by := x - column.position.x
	column.offset_left += by
	column.offset_right += by


## The slide that moves `column` now, null when it stands still.
static func __slide_of(column: Control) -> Tween:
	var tw: Tween = column.get_meta("slide_tween") if column.has_meta("slide_tween") else null
	return tw if tw != null and tw.is_valid() else null


## Where `column` stands in its parent when nothing slides.
static func __rest_x(column: Control) -> float:
	return float(column.get_meta("slide_rest_x")) if __slide_of(column) != null else column.position.x


## The left edge on the screen of `column` at rest. What is laid along the column asks this and not
## where the column is: a sliding column is on its way out of the window.
static func resting_left(column: Control) -> float:
	return column.global_position.x + __rest_x(column) - column.position.x


## The left column laid down on the map: it
## slides in from the screen's left edge, its shadow with it, eased out over
## `ui_column_slide_seconds`, and back out eased in when nothing is chosen;
## `done` runs once it is out and hidden (at once with no slide). A slide
## the other way is turned round where it is.
static func slide_column(column: Control, open: bool, done := Callable()) -> void:
	var data := Session.of(column).kernel.data  # once a slide: a lookup walks the tree
	var secs := data.bal("ui_column_slide_seconds")
	var tw := __slide_of(column)
	var sliding := tw != null
	if sliding and bool(column.get_meta("slide_open")) == open:
		return
	if not sliding and column.visible == open:
		if done.is_valid():
			done.call()
		return
	var rest := __rest_x(column)
	if sliding:
		tw.kill()
		column.remove_meta("slide_tween")
	if secs <= 0.0 or not column.is_inside_tree():
		__put_at_x(rest, column)
		column.visible = open
		if done.is_valid():
			done.call()
		return
	var away := -(column.size.x + data.bal("ui_column_slide_clear_px"))
	if open and not column.visible:
		__put_at_x(away, column)
		column.visible = true
	tw = column.create_tween()
	column.set_meta("slide_tween", tw)
	column.set_meta("slide_open", open)
	column.set_meta("slide_rest_x", rest)
	tw.tween_method(__put_at_x.bind(column), column.position.x, rest if open else away, secs) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT if open else Tween.EASE_IN)
	tw.finished.connect(func() -> void:
		column.remove_meta("slide_tween")
		if open:
			return
		column.visible = false
		__put_at_x(rest, column)
		if done.is_valid():
			done.call())
