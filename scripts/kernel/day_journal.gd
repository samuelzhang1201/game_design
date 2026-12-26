class_name DayJournal
extends StateRecord
## What happened in a day, by the phase that wrote it: a part of the day under way
## (DayResolution), and the news of one that ended (TickEngine.Day). A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4).

const ALWAYS: Array[String] = ["works", "arrivals", "couriers", "battles", "sieges", "raids", "supply", "conduct"]
const SOMETIMES: Array[String] = ["start", "host_events", "attacks_ended", "king_advanced"]
## The kinds of the rows an older save keeps both lists in, under `reports`.
const HOST_EVENTS := "host_events"
const ATTACK_ENDED := "attack_ended"

var start: DayStart = null  ## null in a day an older save began
var works: Array = []  ## finished: {cell, building}
var arrivals: Array = []  ## codes, as ArmyMarch.untold_arrivals tells them
var couriers: Array = []  ## CourierArrivals.ride_day's
var battles: Array = []  ## each with the `substep_index` it came in
var sieges: Array = []  ## HostSieges.settle_day's
var raids: Array = []  ## RaidSystem.settle_day's
var supply: Array = []  ## SupplyLines' of the day
var conduct: Array = []  ## ArmyConduct.day_step's
var host_events: Array = []  ## what the enemy's hosts did (EnemyAi)
var attacks_ended: Array = []  ## why each march after a foe ended (ArmyAttack.follow_day)
## In a day without a protocol (DayResolution.is_legacy): the king has gone his day's way.
var king_advanced := false


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return DayStart.new()


## An older save has one list, `reports`, of both kinds, or the hosts' own under `ai`.
func read(d: Dictionary) -> void:
	var row := d.duplicate()
	row.erase("missive_start")   # says what `start` says
	row.erase("king_state")   # and this what the state's own says
	for report: Dictionary in d.get("reports", []):
		if String(report.get("kind", "")) == HOST_EVENTS and not d.has("ai"):
			(row.get_or_add("host_events", []) as Array).append_array(report.get("events", []))
		elif String(report.get("kind", "")) == ATTACK_ENDED:
			(row.get_or_add("attacks_ended", []) as Array).append(report["said"])
	row.erase("reports")
	if d.has("ai"):
		row["host_events"] = d["ai"]
		row.erase("ai")
	super(row)


func has_battle_token(token: String) -> bool:
	return battles.any(func(event: Dictionary) -> bool: return event.get("token", "") == token)
