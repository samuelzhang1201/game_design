class_name BattleRite
extends StateRecord
## Where the rites before a field battle stand (BattleParley): a choice waiting for the king,
## the champions' step settled that day, or what the king himself did for his men.

const SOMETIMES: Array[String] = ["pending", "day", "token", "duel", "king"]

var pending: Choice = null
var day := -1
## The settled choice's token; `pending` has its own.
var token := ""
var duel: Duel = null
## null while the king has done nothing.
var king: KingsRite = null


static func from_dict(d: Dictionary) -> BattleRite:
	var rite := BattleRite.new()
	rite.read(d)
	return rite


static func waiting(choice: Choice) -> BattleRite:
	var rite := BattleRite.new()
	rite.pending = choice
	return rite


static func settled(p_day: int, p_token: String, p_duel: Duel) -> BattleRite:
	var rite := BattleRite.new()
	rite.day = p_day
	rite.token = p_token
	rite.duel = p_duel
	return rite


func _always() -> Array[String]:
	return []


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(field: String) -> StateRecord:
	match field:
		"pending":
			return Choice.new()
		"duel":
			return Duel.new()
		"king":
			return KingsRite.new()
	return super._new_part(field)


## A choice of the parley the king has not answered: the envoys' (`step` of BattleEnvoys, and
## `called` the enemy's opening), the champions' (`called` the enemy's caller, "" for none) or the
## king's rite (BattleKingsRite).
class Choice:
	extends StateRecord
	const ALWAYS: Array[String] = ["token", "kind", "battle_id", "step", "called", "choices", "selected"]
	var token := ""
	var kind := ""
	var battle_id := 0
	var step := ""
	var called := ""
	var choices: Array = []
	var selected := ""

	func _always() -> Array[String]:
		return ALWAYS


## The champions' step as it ended: who challenged, who rode or refused, the fight and its fate.
class Duel:
	extends StateRecord
	const ALWAYS: Array[String] = ["called_by", "crown", "enemy", "crown_code", "enemy_code",
		"refused_by", "winner", "fate", "passes", "lapsed", "effects"]
	var called_by := ""  ## a side, "" when nobody called
	var crown := ""      ## the crown's champion
	var enemy := ""
	var crown_code := ""  ## the units they ride from
	var enemy_code := ""
	var refused_by := ""
	var winner := ""
	var fate := ""
	var passes := 0
	var lapsed := false
	## What it cost and gave: {kind, who, delta, reason}, as the battle's report takes them.
	var effects: Array = []

	func _always() -> Array[String]:
		return ALWAYS


## What the king did before the lines went forward (BattleKingsRite).
class KingsRite:
	extends StateRecord
	const ALWAYS: Array[String] = ["kind", "man", "effects"]
	var kind := ""  ## "raise", "pray", "banner" or "strike"
	var man := ""   ## the banneret, "" for another rite
	## What it cost and gave, as a Duel's.
	var effects: Array = []

	func _always() -> Array[String]:
		return ALWAYS
