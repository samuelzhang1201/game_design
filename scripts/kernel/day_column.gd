class_name DayColumn
extends Regiment
## A regiment on the march today, as the day's movement phase found it: a courier or a change of
## route later in the day does not replace the order it walks by (ArmyMarch.march_day_saved). A
## part of the day under way (DayResolution.march_entries).

const TODAY: Array[String] = ["finish_today", "day_budget_m"]
const WALKED: Array[String] = ["day_walked_m", "day_detoured", "march_step"]

var finish_today := false  ## its budget reaches the end of its road
var day_budget_m := 0  ## what it may walk today
var day_walked_m := 0
var day_detoured := false  ## it went round somebody
var march_step: Array[int] = []  ## the last it walked, [absolute day, substep]; [] before the first


func _always() -> Array[String]:
	return super() + TODAY


func _sometimes() -> Array[String]:
	return super() + WALKED


static func of_unit(unit: Regiment, budget_m: int) -> DayColumn:
	var column := DayColumn.new()
	column.read(unit.to_dict())
	column.day_budget_m = budget_m
	return column
