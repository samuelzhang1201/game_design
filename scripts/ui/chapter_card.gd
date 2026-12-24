class_name ChapterCard
extends Control
## A card over the whole window (scenes/screens/chapter_card.tscn): a picture, a title, a
## line and one way on. One screen for every card of the chapter: a row of
## data/story/chapter_cards.csv (ChapterCards) gives the words and the picture.
## ShellCards opens it and hears `passed`.

## The player went on from the card.
signal passed(card: String)

const ART_DIR := "res://assets/2D/"

## What may stand over the card (the pause menu): while one of these shows, the keys are its.
var above: Array[Control] = []
var __row: Dictionary = {}
var __data: DataRepository


func _ready() -> void:
	%Continue.pressed.connect(__go_on)


func open(data: DataRepository, row: Dictionary) -> void:
	__data = data
	__row = row
	%Picture.texture = UiPalette.load_art(ART_DIR + String(row["picture"]))
	__reword()
	visible = true


func close() -> void:
	visible = false


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		__reword()


func __reword() -> void:
	if __row.is_empty():
		return
	%Title.text = Words.data_line(__data, __row, "title")
	%Line.text = Words.data_line(__data, __row, "line")


func __go_on() -> void:
	if not visible:
		return
	close()
	passed.emit(String(__row["card_id"]))


## Space and Enter go on. Esc opens the pause menu over the card; no other key reaches what
## lies under it (R restarts a reign).
func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or event.is_action("ui_cancel"):
		return
	for c: Control in above:
		if c != null and c.visible:
			return
	get_viewport().set_input_as_handled()
	if event.is_action_pressed("ui_accept"):
		__go_on()
