class_name Occupation
extends StateRecord
## One occupied town, either side's: GameState.occupations[town] (SiegeSystem: a capture). A
## StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): read its fields, write it only
## through its methods, on the record Occupation.edit_of hands out. The occupation ends by
## leaving the table.
##
## `town`; `occupier` and `from` (kingdom codes: who holds it now, who held it before); `house`
## (the house the manors went to); `host` (the capturing host, "" for the crown); `by` (the
## taker in words, a message); `day` (absolute, the capture's); `cells` (manor cell string ->
## the house before).

const ALWAYS: Array[String] = ["town", "occupier", "from", "house", "host", "by", "day", "cells"]

var town := ""
var occupier := ""
var from := ""
var house := ""
var host := ""
var by: Variant = ""
var day := 0
## Manor cell (as a string) -> the house that held it before.
var cells: Dictionary = {}


func _always() -> Array[String]:
	return ALWAYS


static func make(town_code: String, side: String, before: String, to_house: String, by_host: String,
		taker: Variant, today: int, houses_before: Dictionary) -> Occupation:
	var o := Occupation.new()
	o.town = town_code
	o.occupier = side
	o.from = before
	o.house = to_house
	o.host = by_host
	o.by = taker
	o.day = today
	o.cells = houses_before.duplicate()
	return o


## Occupation of `town_code`, to be written (StateRecord.edit).
static func edit_of(state: GameState, town_code: String) -> Occupation:
	return edit(state.occupations, town_code) as Occupation


## The host that holds the town now: a garrison left behind (EnemyGarrison.move_on).
func hand_to(holder: String) -> void:
	touch()
	host = holder


## Whether the occupation took manor `cell`.
func took_cell(cell: int) -> bool:
	return cells.has(str(cell))


static func from_dict(d: Dictionary) -> Occupation:
	var o := Occupation.new()
	o.read(d)
	return o


func clone() -> Occupation:
	return super() as Occupation
