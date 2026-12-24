class_name PendingRound
extends StateRecord
## The round of a battle that is drawn and priced but not yet written: BattleSystem plans it,
## keeps it on the battle until its losses are applied, and applies the same one on a retry.
## The save calls `number` "round". A StateRecord.

const ALWAYS: Array[String] = ["day", "number", "att", "def", "tier", "att_power", "def_power",
	"odds", "roll", "eff", "pairs", "contexts", "costs", "charged", "reason"]
const SOMETIMES: Array[String] = ["unit_actions"]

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
var unit_actions: Dictionary[String, UnitAction] = {}   ## by unit; an older save's round has none


## What the round takes from the units, and the tier its verdict falls in.
class Toll:
	extends StateRecord
	const ALWAYS: Array[String] = ["tier", "wounded_share_permille", "unit_loss_permille", "unit_morale"]
	var tier := ""
	var wounded_share_permille := 0
	var unit_loss_permille: Dictionary = {}
	var unit_morale: Dictionary = {}

	func _always() -> Array[String]:
		return ALWAYS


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
