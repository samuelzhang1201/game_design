class_name PendingRound
extends StateRecord
## The round of a battle that is drawn and priced but not yet written: BattleSystem plans it,
## keeps it on the battle until its losses are applied, and applies the same one on a retry.
## The save calls `number` "round". A StateRecord.

const ALWAYS: Array[String] = ["day", "number", "att", "def", "tier", "att_power", "def_power",
	"odds", "roll", "eff", "contexts", "costs", "reason"]
## A round an older save planned may lack these; one planned now has them unless they are empty.
const SOMETIMES: Array[String] = ["pairs", "charged", "unit_actions"]

var day := 0
var number := 0
var att: Array[String] = []   ## the units that fight it, by side
var def: Array[String] = []
var tier: Toll = null
var att_power := 0
var def_power := 0
var odds := 0
var roll := 0
var eff := 0
var pairs: Array[LinePair] = []
var contexts: Dictionary[String, Context] = {}      ## by side
var costs: Array[Cost] = []
var charged: Array[String] = []
var reason: Variant = ""                            ## what the personnel ledger writes of it
var unit_actions: Dictionary[String, UnitAction] = {}   ## by unit; empty only in an older save's round


## What a round takes from the units (BattleRounds.apply_round), and the tier its verdict falls
## in. A planned round names each unit's share and morale; a side may also be named whole
## (`attacker_…`, `defender_…`).
class Toll:
	extends StateRecord
	const SOMETIMES: Array[String] = ["tier", "wounded_share_permille", "unit_loss_permille",
		"unit_morale", "unit_morale_permille", "attacker_loss_permille", "defender_loss_permille",
		"attacker_morale", "defender_morale"]
	var tier := ""
	var wounded_share_permille := 0
	var unit_loss_permille: Dictionary = {}     ## {unit: permille of its men}, over its side's
	var unit_morale: Dictionary = {}            ## {unit: morale points}, over its side's
	var unit_morale_permille: Dictionary = {}   ## {unit: a share of its side's morale}
	var attacker_loss_permille := 0
	var defender_loss_permille := 0
	var attacker_morale := 0
	var defender_morale := 0

	static func from_dict(d: Dictionary) -> Toll:
		var t := Toll.new()
		t.read(d)
		return t

	func _always() -> Array[String]:
		return []

	func _sometimes() -> Array[String]:
		return SOMETIMES


## How one side fares in it: the phase and the share of the losses it takes.
class Context:
	extends StateRecord
	const ALWAYS: Array[String] = ["kind", "loss_permille", "reason"]
	var kind := ""
	var loss_permille := 0
	var reason: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS


## The supplies an attack costs a unit.
class Cost:
	extends StateRecord
	const ALWAYS: Array[String] = ["code", "supplies", "reason"]
	var code := ""
	var supplies := 0
	var reason: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Toll.new()


static func from_dict(d: Dictionary) -> PendingRound:
	var r := PendingRound.new()
	r.read(d)
	return r


func to_dict() -> Dictionary:
	var d := super()
	d["round"] = d["number"]
	d.erase("number")
	return d


func read(d: Dictionary) -> void:
	var row := d.duplicate()
	if row.has("round"):
		row["number"] = row["round"]
		row.erase("round")
	super(row)
