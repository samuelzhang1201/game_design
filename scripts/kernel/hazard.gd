class_name Hazard
extends StateRecord
## One hazard laid over some cells for a while (dearth, plague, a raided manor): a row of
## GameState.hazards by its id, kept after it has ended (Hazards seeds, lays and settles them). A
## StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const ALWAYS: Array[String] = ["kind", "label", "cells", "start", "end", "source"]

var kind := ""  ## a row of data/army/hazard_kinds.csv
## The message of the name: the map pack's mirrored cell (map.hazard.*) or, of one the kernel
## laid, hazard.label.*. An older save holds a pack's name as its English String. A reader
## nests it, never String() it.
var label: Variant = ""
var cells: Array[int] = []
var start := 0  ## the first month it holds
var end := -1  ## the month it is over by; -1 for one with no end of itself
var source := ""  ## "pack", "event", or what laid it


func _always() -> Array[String]:
	return ALWAYS


## Whether it holds this month.
func is_active(state: GameState) -> bool:
	return start <= state.tick and (end < 0 or state.tick < end)


## The months it still holds; -1 for one with no end of itself.
func months_left(state: GameState) -> int:
	return -1 if end < 0 else maxi(end - state.tick, 0)
