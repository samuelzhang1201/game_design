class_name Battle
extends StateRecord
## One field battle: a record of GameState.battles (BattleSystem). The save keeps its row flat,
## so what belongs together is a flat part (StateRecord, FLAT PARTS) made with the battle: the
## ground, the conduct of the two sides, the talk before blows, the flight, what happened and the
## book kept for the report. A field saved only sometimes is saved when it is not at rest; its
## value at rest is one that never occurs (-1 for a day or an axis, "" or empty), except
## `tactics`, where empty is real and null is none.

const ALWAYS: Array[String] = ["id", "att", "def", "start_day", "rounds", "town"]
const SOMETIMES: Array[String] = ["last_resolved_day", "quiet_since", "ended", "finished",
	"sources", "pending_round"]
const FLAT: Array[String] = ["spot", "ground", "conduct", "talk", "flight", "happenings", "book"]

var id := 0
var att: Array[String] = []
var def: Array[String] = []
var start_day := 0
var rounds := 0
## The town it is fought at, "" in the open field.
var town := ""

var last_resolved_day := -1
## The day since which nobody has struck, -1 while they fight.
var quiet_since := -1
## Only an older save has these: a battle already over.
var ended := false
var finished := false
## The battles merged into this one, by their id.
var sources: Dictionary[String, Absorbed] = {}
## The round drawn and priced but not yet written (BattleSystem), null between rounds.
var pending_round: PendingRound = null

## Where it is fought, or null in a save from before battles had a place.
var spot: Spot = null
var ground := Ground.new()
var conduct := Conduct.new()
var talk := Talk.new()
var flight := Flight.new()
var happenings := Happenings.new()
var book := Book.new()


## The units of `side`, "att" or "def".
func units(side: String) -> Array[String]:
	return att if side == "att" else def


## The point it is fought at, the origin for a battle with no place.
func at() -> Vector2i:
	return spot.at() if spot != null else Vector2i.ZERO


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _flat() -> Array[String]:
	return FLAT


func _new_part(field: String) -> StateRecord:
	match field:
		"pending_round":
			return PendingRound.new()
		"spot":
			return Spot.new()
		"ground":
			return Ground.new()
		"conduct":
			return Conduct.new()
		"talk":
			return Talk.new()
		"flight":
			return Flight.new()
		"happenings":
			return Happenings.new()
		"book":
			return Book.new()
		"sources":
			return Absorbed.new()
	return super._new_part(field)


## A plain copy of the units of `side`, for a row the save keeps: a typed list in such a row
## is not what a save reads back.
func codes(side: String) -> Array:
	var out: Array = []
	out.assign(units(side))
	return out


static func from_dict(d: Dictionary) -> Battle:
	var b := Battle.new()
	b.read(d)
	return b


## The point of the field, metres on the map.
class Spot:
	extends StateRecord
	const ALWAYS: Array[String] = ["place_x_m", "place_y_m"]
	var place_x_m := 0
	var place_y_m := 0

	func _init(at := Vector2i.ZERO) -> void:
		place_x_m = at.x
		place_y_m = at.y

	func at() -> Vector2i:
		return Vector2i(place_x_m, place_y_m)

	func _always() -> Array[String]:
		return ALWAYS


## How the two sides are drawn up (BattleDeployment).
class Ground:
	extends StateRecord
	const SOMETIMES: Array[String] = ["cells", "cells_version", "formed_day", "joined_day",
		"deployed_day", "standoff", "deployment_axis_deg", "reserves"]
	## {unit: its cell}.
	var cells: Dictionary = {}
	var cells_version := 0
	## {unit: the day it formed}.
	var formed_day: Dictionary = {}
	## The day the lines joined, -1 before.
	var joined_day := -1
	var deployed_day := -1
	var standoff := false
	## Degrees, 0 to 359; -1 before the sides were drawn up.
	var deployment_axis_deg := -1
	var reserves: Dictionary = {}

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## What each side does and who leads it.
class Conduct:
	extends StateRecord
	const SOMETIMES: Array[String] = ["actions", "commanders", "commander_nominees",
		"commander_nominee_seq", "tactics", "hint", "formations", "unit_formations",
		"inspire_cooldown", "inspire_until"]
	## {side: its order}.
	var actions: Dictionary = {}
	var commanders: Dictionary = {}
	var commander_nominees: Dictionary = {}
	var commander_nominee_seq: Dictionary = {}
	## {unit: tactic} once the choice was offered, {} included; null before.
	var tactics: Variant = null
	var hint: Dictionary = {}
	var formations: Dictionary = {}
	var unit_formations: Dictionary = {}
	var inspire_cooldown: Dictionary = {}
	var inspire_until: Dictionary = {}

	## The tactics chosen so far; empty while none was offered.
	func chosen() -> Dictionary:
		return tactics if tactics != null else {}

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## What was said before blows: the frozen terms (BattleRules) and the rites (BattleParley).
class Talk:
	extends StateRecord
	const SOMETIMES: Array[String] = ["parley", "rites"]
	var parley: Dictionary = {}
	var rites: Dictionary = {}

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## Who broke, who fled and what was left behind.
class Flight:
	extends StateRecord
	const SOMETIMES: Array[String] = ["broken", "brought", "routed_side", "withdrawal_costs",
		"abandoned_supplies"]
	## {unit: true}.
	var broken: Dictionary = {}
	## {side: the units it brought}.
	var brought: Dictionary = {}
	var routed_side := ""
	var withdrawal_costs: Array = []
	var abandoned_supplies: Dictionary = {}

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The battle's events: the checks drawn, the changes they made, those who came.
class Happenings:
	extends StateRecord
	const SOMETIMES: Array[String] = ["event_checks", "event_modifiers", "event_reinforcements",
		"event_reinforcements_consumed", "reinforcement_evidence"]
	var event_checks: Dictionary = {}
	var event_modifiers: Array = []
	var event_reinforcements: Array = []
	var event_reinforcements_consumed: Array = []
	var reinforcement_evidence: Array = []

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## What the report is written from.
class Book:
	extends StateRecord
	const SOMETIMES: Array[String] = ["personnel_entries", "unit_entries", "report_events",
		"report_outcome", "family_changes", "family_loss_ids",
		"command_unions"]
	var personnel_entries: Dictionary = {}
	var unit_entries: Dictionary = {}
	var report_events: Array = []
	var report_outcome: Dictionary = {}
	var family_changes: Array = []
	var family_loss_ids: Array = []
	## The commanders chosen when two sides of a battle merged (BattleCommand).
	var command_unions: Array = []

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A battle merged into another: the side-level state it had (BattleMerge.SOURCE_KEYS).
class Absorbed:
	extends StateRecord
	const SOMETIMES: Array[String] = ["start_day"]
	const FLAT: Array[String] = ["spot", "conduct", "talk", "flight"]
	var start_day := 0
	var spot: Spot = null
	var conduct := Conduct.new()
	var talk := Talk.new()
	var flight := Flight.new()

	static func from_dict(d: Dictionary) -> Absorbed:
		var a := Absorbed.new()
		a.read(d)
		return a

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _flat() -> Array[String]:
		return FLAT

	func _new_part(field: String) -> StateRecord:
		match field:
			"spot":
				return Spot.new()
			"conduct":
				return Conduct.new()
			"talk":
				return Talk.new()
		return Flight.new()
