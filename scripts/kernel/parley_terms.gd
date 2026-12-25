class_name ParleyTerms
extends StateRecord
## What the two sides of a battle froze at contact (BattleRules.freeze): each side's law and
## proposal on every clause, what they agreed and did not, and who is bound.

const SOMETIMES: Array[String] = ["agreed", "rejected", "battle_id", "received", "representatives",
	"proposals", "reason", "parties"]

## By clause.
var agreed: Dictionary[String, Term] = {}
var rejected: Dictionary[String, Split] = {}
var battle_id := 0
var received: Received = null
var representatives: Representatives = null
var proposals: Proposals = null
## A message (Msg).
var reason: Variant = ""
## Null only in an older save, until the next writer of the battle names them (BattleRules).
var parties: Parties = null


static func from_dict(d: Dictionary) -> ParleyTerms:
	var terms := ParleyTerms.new()
	terms.read(d)
	return terms


func _always() -> Array[String]:
	return []


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(field: String) -> StateRecord:
	match field:
		"received":
			return Received.new()
		"representatives":
			return Representatives.new()
		"proposals":
			return Proposals.new()
		"parties":
			return Parties.new()
	return super._new_part(field)


## One clause as a side would have it: what was proposed, and what was agreed.
class Term:
	extends StateRecord
	const ALWAYS: Array[String] = ["policy", "scope", "until_day", "end_condition", "conditions"]
	var policy := ""
	var scope := ""
	var until_day := 0  ## 0: no last day
	var end_condition := ""
	var conditions: Dictionary = {}

	static func from_dict(d: Dictionary) -> Term:
		var term := Term.new()
		term.read(d)
		return term

	## Whether every condition of the two is the same.
	func same_as(other: Term) -> bool:
		return to_dict() == other.to_dict()

	func _always() -> Array[String]:
		return ALWAYS


## A clause the two sides did not agree: what each proposed, null for nothing.
class Split:
	extends StateRecord
	const ALWAYS: Array[String] = ["ours", "theirs", "reason"]
	var ours: Term = null
	var theirs: Term = null
	var reason: Variant = ""

	func _always() -> Array[String]:
		return ALWAYS

	func _new_part(_field: String) -> StateRecord:
		return Term.new()


## The law each side's representative follows, by clause.
class Received:
	extends StateRecord
	const ALWAYS: Array[String] = ["att", "def"]
	var att: Dictionary[String, LawVersion] = {}
	var def: Dictionary[String, LawVersion] = {}

	func of(side: String) -> Dictionary[String, LawVersion]:
		return att if side == "att" else def

	func _always() -> Array[String]:
		return ALWAYS


## What each side proposes, by clause.
class Proposals:
	extends StateRecord
	const ALWAYS: Array[String] = ["att", "def"]
	var att: Dictionary[String, Term] = {}
	var def: Dictionary[String, Term] = {}

	func of(side: String) -> Dictionary[String, Term]:
		return att if side == "att" else def

	func _always() -> Array[String]:
		return ALWAYS


## The unit whose laws each side brought.
class Representatives:
	extends StateRecord
	const ALWAYS: Array[String] = ["att", "def"]
	var att := ""
	var def := ""

	func _always() -> Array[String]:
		return ALWAYS


## The units each side's agreement binds.
class Parties:
	extends StateRecord
	const ALWAYS: Array[String] = ["att", "def"]
	var att: Array[String] = []
	var def: Array[String] = []

	func of(side: String) -> Array[String]:
		return att if side == "att" else def

	func _always() -> Array[String]:
		return ALWAYS
