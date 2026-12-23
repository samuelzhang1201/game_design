class_name GraphicsPage
extends Control
## The Graphics page of the settings (scenes/screens/graphics_page.tscn): quality, frame rate,
## the counter, day and night. One page for the title and the pause menu, opened by their
## Graphics row (GameSettings.graphics_asked) and made by GameRoot. The map shows round it, so a
## choice is seen as it is made.

signal closed


func _ready() -> void:
	%Back.pressed.connect(close)


## Takes the settings' rows, above Back.
func take_rows(rows: Array[Button]) -> void:
	for b in rows:
		%Rows.add_child(b)


func open() -> void:
	visible = true


func close() -> void:
	if visible:
		visible = false
		closed.emit()


## No key reaches what is under the page (Space begins a reign, R restarts one); Esc closes it.
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey:
		return
	if event.is_action_pressed("ui_cancel"):
		close()
	get_viewport().set_input_as_handled()
