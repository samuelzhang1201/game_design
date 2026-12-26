class_name BattleRecord
extends StateRecord
## What a battle came to: the record GameState.battle_records keeps under its id once it is over
## (BattleReport.snapshot), never changed after. It is the kernel's truth; what a realm is told of
## it is a filtered copy (BattleReport.for_realm). The entries a battle under way keeps of its men
## and units (Battle.Book) are its parts too. A StateRecord.

const ALWAYS: Array[String] = ["battle_id", "start_day", "end_day", "rounds", "town", "personnel",
	"identities", "entries", "reinforcements", "prisoners", "place", "duration_days", "participants",
	"formations", "orders", "equipment", "supplies", "events", "family_changes"]
const SOMETIMES: Array[String] = ["place_x_m", "place_y_m", "custody", "hint", "outcome", "agreements"]

var battle_id := -1
var start_day := 0
var end_day := 0
var rounds := 0
var town := ""
## Metres on the map, null in the record of a battle with no place.
var place_x_m: Variant = null
var place_y_m: Variant = null
var place: Variant = ""   ## its name, a message
var duration_days := 0
var personnel := Tally.new()
var identities: Dictionary[String, Tally] = {}   ## {"commoner", "noble": its count}
var entries: Dictionary[String, PersonnelEntry] = {}   ## by cohort
var participants: Array[Participant] = []
var reinforcements: Array[Battle.Arrival] = []
var prisoners: Array[Captive] = []
## Those captives and who held them, kept although empty (`keep`): an older record has none.
var custody: Array[Custody] = []
var formations: Dictionary[String, Battle.Formation] = {}   ## by side
var hint: Battle.Hint = null   ## the commander's word on one unit (Battle.Conduct)
var orders: Array[BattleOrder] = []
var equipment: Array[Gear] = []
var supplies: Array[Stores] = []
var events: Array = []   ## the rows of its days, then of its events
var family_changes: Array[Grief] = []
var outcome: Outcome = null   ## how it ended
## The parleys that bind after it (BattleRules.agreements): its own and those of the battles merged
## into it, each with its parties. An older record has none.
var agreements: Array[ParleyTerms] = []


## How a battle ended.
class Outcome:
	extends StateRecord
	const ALWAYS: Array[String] = ["why", "winner", "town"]
	var why := ""
	var winner := ""
	var town := ""

	func _init(p_why := "", p_winner := "", p_town := "") -> void:
		why = p_why
		winner = p_winner
		town = p_town

	func _always() -> Array[String]:
		return ALWAYS


## One side's men, counted.
class Count:
	extends StateRecord
	const ALWAYS: Array[String] = ["participants", "fit", "wounded", "dead", "captured", "released"]
	var participants := 0
	var fit := 0
	var wounded := 0
	var dead := 0
	var captured := 0
	var released := 0

	func _always() -> Array[String]:
		return ALWAYS


## Both sides' men.
class Tally:
	extends StateRecord
	const ALWAYS: Array[String] = ["att", "def"]
	var att := Count.new()
	var def := Count.new()

	## The count of `which`, "att" or "def".
	func side(which: String) -> Count:
		return att if which == "att" else def

	func _always() -> Array[String]:
		return ALWAYS


## A cohort as it entered a battle, and what became of it if its unit left.
class PersonnelEntry:
	extends StateRecord
	const ALWAYS: Array[String] = ["unit_code", "side", "counts", "identity", "person_id"]
	const SOMETIMES: Array[String] = ["exit_counts", "outside_delta", "away_survivors"]
	var unit_code := ""
	var side := ""
	var counts: Dictionary = {}   ## {personnel state: men} on entry
	var identity := ""
	var person_id := ""
	var exit_counts: Dictionary = {}     ## as `counts`, when its unit left; {} while it fights
	var outside_delta: Dictionary = {}   ## what befell it between two visits, by state
	var away_survivors := 0

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A unit as it entered a battle.
class UnitEntry:
	extends StateRecord
	const ALWAYS: Array[String] = ["code", "side", "commander_id", "supplies", "day"]
	const SOMETIMES: Array[String] = ["label", "realm", "exit_supplies"]
	var code := ""
	var side := ""
	var label: Variant = ""   ## a unit's name; an older save lacks it and the realm
	var realm := ""
	var commander_id := ""
	var supplies := 0
	var day := 0
	var exit_supplies: Variant = null   ## what it carried when it left, null while it fights

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## A unit as the record tells of it.
class Participant:
	extends UnitEntry
	var fled: Variant = null      ## the fit men who fled; an older record says nothing
	var commander: Variant = ""   ## its commander's name, a message
	var tactic := ""

	func _sometimes() -> Array[String]:
		return super() + (["fled", "commander", "tactic"] as Array[String])


## A named captive.
class Named:
	extends StateRecord
	const ALWAYS: Array[String] = ["id", "name"]
	var id := ""
	var name: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS


## Captives taken in the battle, with their holder's name and theirs.
class Captive:
	extends PrisonerBatch
	var holder_label: Variant = ""
	var named: Array[Named] = []

	func _sometimes() -> Array[String]:
		return super() + (["holder_label", "named"] as Array[String])


## The arms a surrender gave up, of one unit.
class Gear:
	extends StateRecord
	const ALWAYS: Array[String] = ["unit_code", "equipment", "reason"]
	var unit_code := ""
	var equipment: Dictionary = {}
	var reason: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS


## What a unit carried into the battle and out of it.
class Stores:
	extends StateRecord
	const ALWAYS: Array[String] = ["unit_code", "before", "after"]
	var unit_code := ""
	var before := 0
	var after := 0

	func _always() -> Array[String]:
		return ALWAYS


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(field: String) -> StateRecord:
	match field:
		"outcome":
			return Outcome.new()
		"hint":
			return Battle.Hint.new()
	return super._new_part(field)


static func from_dict(d: Dictionary) -> BattleRecord:
	var r := BattleRecord.new()
	r.read(d)
	return r


## What one of the crown's people thinks of it that their family lost men: a row of a battle's
## record (family_changes).
class Grief:
	extends StateRecord
	const ALWAYS: Array[String] = ["family", "person", "delta", "reason"]
	var family := ""
	var person := ""
	var delta := 0
	var reason: Variant = ""

	func _init(p_family := "", p_person := "", p_delta := 0, p_reason: Variant = "") -> void:
		family = p_family
		person = p_person
		delta = p_delta
		reason = p_reason

	func _always() -> Array[String]:
		return ALWAYS


## Captives as a battle's record tells of them: with the realms that held them until its fighting
## took them away.
class Custody:
	extends PrisonerBatch

	var previous_holder_realms: Array[String] = []


	func _always() -> Array[String]:
		return super() + (["previous_holder_realms"] as Array[String])
