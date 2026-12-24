class_name LineCard
extends RefCounted
## A card of plain lines: a title and what is under it, each a text or a message (Msg). The
## kernel makes it, the screens write the words. A thing with fields, a portrait or orders of
## its own has a card of the other kind (MapCards).

var title: Variant = ""
var lines: Array = []


func _init(p_title: Variant, p_lines: Array) -> void:
	title = p_title
	lines = p_lines
