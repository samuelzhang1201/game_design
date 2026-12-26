class_name Battle
extends StateRecord
## One field battle: a record of GameState.battles (BattleSystem). What one side has is a `Side`,
## `att` and `def`. The rest of the row is flat: what belongs together is a flat part
## (StateRecord, FLAT PARTS) made with the battle: the ground, the conduct, the talk before blows,
## the flight, what happened and the book kept for the report. A field saved only sometimes is saved when it is not at rest; its
## value at rest is one that never occurs (-1 for a day or an axis, "" or empty), except
## `tactics`, where empty is real and null is none.

const SIDES := ["att", "def"]   # who came, and who stood
const ALWAYS: Array[String] = ["id", "att", "def", "start_day", "rounds", "town"]
const SOMETIMES: Array[String] = ["last_resolved_day", "quiet_since", "ended", "finished",
	"sources", "pending_round"]
const FLAT: Array[String] = ["spot", "ground", "conduct", "talk", "flight", "happenings", "book"]

## The keys under which an older save keeps what each side has, by side, and the field of `Side`.
const OLD_SIDE_KEYS: Dictionary[String, String] = {"actions": "order", "commanders": "commander",
	"commander_nominees": "nominee", "commander_nominee_seq": "nominee_seq", "formations": "formation",
	"inspire_cooldown": "inspire_cooldown", "inspire_until": "inspire_until", "brought": "brought"}

var id := 0
var att := Battle.Side.new()
var def := Battle.Side.new()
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


## The side `which`, "att" or "def".
func side(which: String) -> Battle.Side:
	return att if which == "att" else def


## The side that stands against `which`.
func opposite(which: String) -> Battle.Side:
	return def if which == "att" else att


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


static func from_dict(d: Dictionary) -> Battle:
	var b := Battle.new()
	b.read(d)
	return b


func read(d: Dictionary) -> void:
	super(by_side(d))


## The battle `code` fights in, null when none.
static func of(state: GameState, code: String) -> Battle:
	for b: Battle in state.battles:
		if code in b.att.units or code in b.def.units:
			return b
	return null


## The battle with this id (an alias resolves to its survivor), null when none.
static func by_id(state: GameState, id: int) -> Battle:
	var i := __index_of(state, id)
	return state.battles[i] if i >= 0 else null


## The battle a caller is about to write, null when none. A writer takes it here or from edit_all;
## a reader takes of or by_id. Its change key has moved already.
static func edit_of(state: GameState, id: int) -> Battle:
	var i := __index_of(state, id)
	return __edit_at(state, i) if i >= 0 else null


## Every battle, in their order, for a caller that writes them.
static func edit_all(state: GameState) -> Array[Battle]:
	for i: int in state.battles.size():
		__edit_at(state, i)
	return state.battles


static func __index_of(state: GameState, id: int) -> int:
	id = canonical(state, id)
	for i: int in state.battles.size():
		if state.battles[i].id == id:
			return i
	return -1


static func __edit_at(state: GameState, i: int) -> Battle:
	var battle := edit_at(state.battles, i) as Battle
	battle.touch()
	return battle


static func side_of(battle: Battle, code: String) -> String:
	if battle == null:
		return ""
	for side: String in SIDES:
		if code in battle.side(side).units:
			return side
	return ""


## Every agreement the battle carries: its own, then each absorbed source's (in id order).
static func agreements(battle: Battle) -> Array[ParleyTerms]:
	var out: Array[ParleyTerms] = []
	if battle == null:
		return out
	if battle.talk.parley != null:
		out.append(__with_parties(battle))
	var ids: Array = (battle.sources as Dictionary).keys()
	ids.sort()
	for id: Variant in ids:
		var parley := battle.sources[id].talk.parley
		if parley != null:
			out.append(parley)
	return out


## True when an agreement that sets `clause` to `policy` binds one of `members`. With a `target` the target
## must be a party on the agreement's other side; without one the object cannot be confirmed, so it applies.
static func binds(battle: Battle, clause: String, policy: String, today: int, members: Array, target: String) -> bool:
	return binds_in(agreements(battle), clause, policy, today, members, target)


## `binds` over the agreements themselves, as a battle's record keeps them.
static func binds_in(parleys: Array[ParleyTerms], clause: String, policy: String, today: int, members: Array, target: String) -> bool:
	for parley in parleys:
		if __policy(parley, clause, today) != policy or parley.parties == null:
			continue
		for code: String in members:
			for side: String in SIDES:
				if not code in parley.parties.of(side):
					continue
				var other := "def" if side == "att" else "att"
				if target == "" or target in parley.parties.of(other):
					return true
	return false


static func __policy(parley: ParleyTerms, clause: String, today: int) -> String:
	var term: ParleyTerms.Term = parley.agreed.get(clause)
	if term == null or (term.until_day > 0 and today > term.until_day):
		return ""
	return term.policy


## The battle's own agreement with its parties named. It is read, never written: a parley saved
## without them is filled by the next writer of the battle (ensure_parties).
static func __with_parties(battle: Battle) -> ParleyTerms:
	var parley := battle.talk.parley
	if parley.parties != null:
		return parley
	var named := parley.clone() as ParleyTerms
	named.parties = members_of(battle)
	return named


static func members_of(battle: Battle) -> ParleyTerms.Parties:
	var parties := ParleyTerms.Parties.new()
	for side: String in SIDES:
		var codes: Array = battle.side(side).codes()
		codes.sort()
		parties.of(side).assign(codes)
	return parties


## The id a (possibly merged-away) battle id stands for (BattleMerge aliases, chains too).
static func canonical(state: GameState, id: int) -> int:
	var hops := 0
	while state.battle_aliases.has(str(id)) and hops < 64:
		id = int(state.battle_aliases[str(id)])
		hops += 1
	return id


## `row` with what each side has under its side. An older save keeps the units as two lists and
## the rest under keys of their own, by side (OLD_SIDE_KEYS): they are turned round here, and
## nowhere else.
static func by_side(row: Dictionary) -> Dictionary:
	if not (row.get("att") is Array or row.get("def") is Array or OLD_SIDE_KEYS.keys().any(
			func(key: String) -> bool: return row.has(key))):
		return row
	var out := row.duplicate()
	for which: String in ["att", "def"]:
		var had: Variant = row.get(which)
		var turned: Dictionary = {}
		if had is Dictionary:
			turned = (had as Dictionary).duplicate()
		elif had is Array:
			turned["units"] = had
		for key: String in OLD_SIDE_KEYS:
			var both: Variant = row.get(key)
			if both is Dictionary and (both as Dictionary).has(which):
				turned[OLD_SIDE_KEYS[key]] = both[which]
		out[which] = turned
	for key: String in OLD_SIDE_KEYS:
		out.erase(key)
	return out


## Whether a saved row has a list of units for each side, in either form.
static func lists_sides(row: Dictionary) -> bool:
	return ["att", "def"].all(func(which: String) -> bool:
		var had: Variant = row.get(which)
		return had is Array or (had is Dictionary and (had as Dictionary).get("units") is Array))


## One side of a battle: its units, what it was told and who leads it.
class Side:
	extends StateRecord
	const ALWAYS: Array[String] = ["units"]
	const SOMETIMES: Array[String] = ["order", "commander", "nominee", "nominee_seq", "formation",
		"inspire_cooldown", "inspire_until", "brought"]
	var units: Array[String] = []
	## What it was last told, null before any order.
	var order: Order = null
	## The character who leads it, "" for none.
	var commander := ""
	## The one the king named to lead it, and the number of that naming (BattleCommand).
	var nominee := ""
	var nominee_seq := 0
	## How it was last drawn up (BattleFormation), null before it was.
	var formation: Formation = null
	## The day from which it can be inspired again, and the day a reward's heart lasts to.
	var inspire_cooldown := 0
	var inspire_until := 0
	## The units that came to the battle on it, null while none is counted: a side that brought
	## nobody is real (BattleBreak).
	var brought: Variant = null

	## A plain copy of the units, for a row the save keeps: a typed list in such a row is not
	## what a save reads back.
	func codes() -> Array:
		var out: Array = []
		out.assign(units)
		return out

	## The units it is judged by: those it brought, or those it has while none is counted.
	func counted() -> Array:
		return brought if brought != null else codes()

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(field: String) -> StateRecord:
		return Formation.new() if field == "formation" else Order.new()


## What a side was told: the order, why, and the warrant and the day of one of the king's.
class Order:
	extends StateRecord
	const ALWAYS: Array[String] = ["kind", "reason"]
	const SOMETIMES: Array[String] = ["order_id", "day"]
	var kind := ""
	## A message (Msg); an older save may hold a sentence.
	var reason: Variant = ""
	var order_id := ""
	var day := -1

	func _init(p_kind := "", p_reason: Variant = "", p_order_id := "", p_day := -1) -> void:
		kind = p_kind
		reason = p_reason
		order_id = p_order_id
		day = p_day

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A side's or a unit's deployment. No order changes one (BattleFormation.RETIRED): a save's
## stays as it is.
class Formation:
	extends StateRecord
	const SOMETIMES: Array[String] = ["current", "previous", "target", "progress",
		"required_progress", "disorder_until", "last_progress_day", "reason", "order_id"]
	var current := ""
	var previous := ""
	var target := ""
	var progress := 0
	var required_progress := 0
	var disorder_until := 0
	var last_progress_day := 0
	var reason: Variant = ""
	var order_id := 0

	static func from_dict(d: Dictionary) -> Formation:
		var formation := Formation.new()
		formation.read(d)
		return formation

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## What the crown's commander says of one of the foe's units (BattleTacticChoice).
class Hint:
	extends StateRecord
	const ALWAYS: Array[String] = ["by", "unit", "sure", "tactic"]
	var by := ""
	var unit := ""
	var sure := 0
	var tactic := ""

	static func from_dict(d: Dictionary) -> Hint:
		var hint := Hint.new()
		hint.read(d)
		return hint

	func _always() -> Array[String]:
		return ALWAYS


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


## What units are told one by one, and what the crown's commander advises.
class Conduct:
	extends StateRecord
	const SOMETIMES: Array[String] = ["tactics", "hint", "unit_formations"]
	## {unit: tactic} once the choice was offered, {} included; null before.
	var tactics: Variant = null
	## One a battle, not one a side: the word of the crown's commander on one unit.
	var hint: Hint = null
	var unit_formations: Dictionary[String, Formation] = {}

	## The tactics chosen so far; empty while none was offered.
	func chosen() -> Dictionary:
		return tactics if tactics != null else {}

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(_field: String) -> StateRecord:
		return Hint.new()


## What was said before blows: the frozen terms (BattleRules) and the rites (BattleParley).
class Talk:
	extends StateRecord
	const SOMETIMES: Array[String] = ["parley", "rites"]
	var parley: ParleyTerms = null
	var rites: BattleRite = null

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(field: String) -> StateRecord:
		return ParleyTerms.new() if field == "parley" else BattleRite.new()


## Who broke, who fled and what was left behind.
class Flight:
	extends StateRecord
	const SOMETIMES: Array[String] = ["broken", "routed_side", "withdrawal_costs",
		"abandoned_supplies"]
	## {unit: true}.
	var broken: Dictionary = {}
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
	## {the day, as a string: what was checked that day}.
	var event_checks: Dictionary[String, Battle.Check] = {}
	var event_modifiers: Array[Battle.Modifier] = []
	var event_reinforcements: Array[String] = []
	var event_reinforcements_consumed: Array[String] = []
	var reinforcement_evidence: Array[Battle.Arrival] = []

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A day's check for an event (BattleEvents): `event_id` "" when none came.
class Check:
	extends StateRecord
	const ALWAYS: Array[String] = ["token", "event_id"]
	const SOMETIMES: Array[String] = ["draw"]
	var token := ""
	var event_id := ""
	var draw := -1

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## What an event's choice does to a unit's strength and exposure until a day.
class Modifier:
	extends StateRecord
	const ALWAYS: Array[String] = ["token", "unit", "until_day", "permille", "exposure_permille", "reason"]
	var token := ""
	var unit := ""
	var until_day := 0
	var permille := 1000
	var exposure_permille := 1000
	var reason: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS


## A unit that came to a battle under way.
class Arrival:
	extends StateRecord
	const ALWAYS: Array[String] = ["unit", "side", "day", "reason"]
	var unit := ""
	var side := ""
	var day := 0
	var reason: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS


## What the report is written from.
class Book:
	extends StateRecord
	const SOMETIMES: Array[String] = ["personnel_entries", "unit_entries", "report_events",
		"report_outcome", "family_changes", "family_loss_ids",
		"command_unions"]
	var personnel_entries: Dictionary[String, BattleRecord.PersonnelEntry] = {}   ## by cohort
	var unit_entries: Dictionary[String, BattleRecord.UnitEntry] = {}             ## by unit
	var report_events: Array = []
	var report_outcome: BattleRecord.Outcome = null   ## null while it is fought
	var family_changes: Array[BattleRecord.Grief] = []
	var family_loss_ids: Array[String] = []
	## The commanders chosen when two sides of a battle merged (BattleCommand).
	var command_unions: Array = []

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


	func _new_part(_field: String) -> StateRecord:
		return BattleRecord.Outcome.new()

## A battle merged into another: what its sides had (BattleMerge).
class Absorbed:
	extends StateRecord
	const ALWAYS: Array[String] = ["att", "def"]
	const SOMETIMES: Array[String] = ["start_day"]
	const FLAT: Array[String] = ["spot", "talk", "flight"]
	var att := Battle.Side.new()
	var def := Battle.Side.new()
	var start_day := 0
	var spot: Spot = null
	var talk := Talk.new()
	var flight := Flight.new()

	## The side `which`, "att" or "def".
	func side(which: String) -> Battle.Side:
		return att if which == "att" else def

	static func from_dict(d: Dictionary) -> Absorbed:
		var a := Absorbed.new()
		a.read(d)
		return a

	func read(d: Dictionary) -> void:
		super(Battle.by_side(d))

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _flat() -> Array[String]:
		return FLAT

	func _new_part(field: String) -> StateRecord:
		match field:
			"spot":
				return Spot.new()
			"talk":
				return Talk.new()
		return Flight.new()
