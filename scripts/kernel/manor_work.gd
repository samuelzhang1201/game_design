class_name ManorWork
extends StateRecord
## One building going up on a manor: an entry of GameState.manor_works, in the order they were
## begun on each manor (ManorBuildings begins, hurries and ends them). A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4); the save keeps them by manor.

const ALWAYS: Array[String] = ["cell", "building", "start", "days"]
const SOMETIMES: Array[String] = ["done"]
const NOT_STEPPED := -1
const DAY := 1000  ## a day's progress at the plain pace

var cell := 0
var building := ""  ## a row of data/economy/manor_buildings.csv
var start := 0  ## the day it was begun
var days := 0  ## what it takes at the plain pace
## Its progress at the artisans' pace, DAY a day at the plain one; NOT_STEPPED until its first day
## was settled, when the days since `start` stand for it.
var done := NOT_STEPPED


func _init(p_cell := 0, p_building := "", p_start := 0, p_days := 0) -> void:
	cell = p_cell
	building = p_building
	start = p_start
	days = p_days


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## How far along it is on absolute day `today`, 0..1.
func progress(today: int) -> float:
	if days <= 0:
		return 1.0
	if done != NOT_STEPPED:
		return clampf(float(done) / (float(days) * DAY), 0.0, 1.0)
	return clampf(float(today - start) / float(days), 0.0, 1.0)


## The days it still needs from absolute day `today`, at `speed` a day once it has been stepped.
func days_left(today: int, speed: int) -> int:
	if done == NOT_STEPPED:
		return maxi(start + days - today, 0)
	return maxi(ceili(float(days * DAY - done) / float(maxi(speed, 1))), 0)


## The work at `at` in the state, to write.
static func edit_of(state: GameState, at: int) -> ManorWork:
	var work := StateRecord.edit_at(state.manor_works, at) as ManorWork
	work.touch()
	return work


## As the save keeps them: cell -> [{building, start, days, done once it was stepped}].
static func save(works: Array[ManorWork]) -> Dictionary:
	var out := {}
	for work in works:
		var row := work.to_dict()
		row.erase("cell")
		(out.get_or_add(str(work.cell), []) as Array).append(row)
	return out


static func load_saved(saved: Dictionary, works: Array[ManorWork]) -> void:
	for key: String in saved:
		for row: Dictionary in saved[key]:
			var work := ManorWork.new(int(key))
			work.read(row)
			works.append(work)
