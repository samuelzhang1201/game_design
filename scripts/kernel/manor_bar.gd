class_name ManorBar
extends RefCounted
## What the MANORS bars show of one manor (ManorBars): derived, never saved.

var cell := -1
var estimate := false  ## known by a spy's report alone, not by the crown's own books
var people: ManorFigure
var worth: ManorFigure  ## a month, whole gold; null when the report has no word of it


func _init(p_cell: int, p_estimate: bool, p_people: ManorFigure, p_worth: ManorFigure) -> void:
	cell = p_cell
	estimate = p_estimate
	people = p_people
	worth = p_worth
