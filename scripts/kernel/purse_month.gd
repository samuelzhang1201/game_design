class_name PurseMonth
extends StateRecord
## What one purse gained and paid since the month began: one line a reason, summed (Purses).

const ALWAYS: Array[String] = ["lines"]
const SOMETIMES: Array[String] = ["ordered"]

## What the month itself brought and took: dues, wages, the men's food, a raid.
var lines: Array[Change.OfMetric] = []
## What the king's own orders and answers moved: a gift, a loan he asked for.
var ordered: Array[Change.OfMetric] = []


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func count(purse: String, delta: float, reason: Variant, by_king: bool) -> void:
	touch()
	var into := ordered if by_king else lines
	for line in into:
		if typeof(line.reason) == typeof(reason) and line.reason == reason:
			line.delta += delta
			return
	into.append(Change.OfMetric.new(purse, delta, reason))


## What the month came to without the king's own orders.
func gained() -> float:
	return __sum(lines)


## Everything that moved the purse: its figure now less its figure when the month began.
func moved() -> float:
	return __sum(lines) + __sum(ordered)


static func __sum(of: Array[Change.OfMetric]) -> float:
	var sum := 0.0
	for line in of:
		sum += line.delta
	return sum
