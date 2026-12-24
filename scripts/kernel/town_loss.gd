class_name TownLoss
extends StateRecord
## A town of the crown's lost to a siege (DefeatSystem.on_town_lost): GameState.town_losses
## holds one per loss, and the same town, host and day is the key that makes a loss cost the
## crown once. A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4), made once and never
## written.

const ALWAYS: Array[String] = ["town", "host", "day"]

var town := ""
## The host that took it.
var host := ""
## Absolute day.
var day := 0


func _always() -> Array[String]:
	return ALWAYS


static func make(town_code: String, host_code: String, today: int) -> TownLoss:
	var l := TownLoss.new()
	l.town = town_code
	l.host = host_code
	l.day = today
	return l


func is_of(town_code: String, host_code: String, on_day: int) -> bool:
	return town == town_code and host == host_code and day == on_day


static func from_dict(d: Dictionary) -> TownLoss:
	var l := TownLoss.new()
	l.read(d)
	return l


func clone() -> TownLoss:
	return super() as TownLoss
