class_name DayStart
extends StateRecord
## Where a day began, before anything moved: the date, the last letter there was, and how far each
## work had come. The day's news is measured from it, across a pause and a save. A part of
## DayJournal, made once and never written. A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const ALWAYS: Array[String] = ["tick", "day", "missive_id", "works"]

var tick := 0
var day := 1
var missive_id := 0  ## GameState.next_missive_id: a later letter came with the day
var works: Array[ManorWork] = []


func _always() -> Array[String]:
	return ALWAYS


## An older save keeps the works by manor, as the state does.
func read(d: Dictionary) -> void:
	if d.get("works") is Dictionary:
		var row := d.duplicate()
		row.erase("works")
		super(row)
		ManorWork.load_saved(d["works"], works)
	else:
		super(d)


static func of(state: GameState) -> DayStart:
	var start := DayStart.new()
	start.tick = state.tick
	start.day = state.day
	start.missive_id = state.next_missive_id
	for work in state.manor_works:
		start.works.append(work.clone() as ManorWork)
	return start
