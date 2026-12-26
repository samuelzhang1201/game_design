class_name BattleView
extends RefCounted
## What the screens are told of the crown's battles (BattlePresentation.snapshot): copied facts and
## delivered estimates, never battle truth. Its messages are not yet worded.

## The battles the crown has units in.
var battles: Array[Field] = []
## The question that waits for the king, null for none.
var decision: DecisionView = null
## The foe as the crown last had him.
var enemies: Array[Sighting] = []
## What has reached the king of each battle, line by line.
var reports: Array[Line] = []
var detailed_reports: Array[Result] = []
## Null for any realm but the player's.
var prisoners: PrisonerView = null


## The battle `battle_id`, null when the view has none.
func field_of(battle_id: int) -> Field:
	for field in battles:
		if field.id == battle_id:
			return field
	return null


## One battle, from the side of the crown's units.
class Field:
	extends RefCounted
	var id := -1
	var place: Variant = ""
	var units: Array[Troops] = []
	## What the side's men are doing (BattleOrders.kind).
	var action := ""
	## The terms the commanders carry from the parley, a message ("" for none).
	var agreements: Variant = ""
	var orders: Array[SideOrder] = []
	## The orders given by courier, and what came of each.
	var warrants: Array[BattleOrder] = []
	## Null while none stands.
	var duel: Duel = null


class Troops:
	extends RefCounted
	var code := ""
	var label: Variant = ""
	var commander: Variant = ""
	## How it stands as the king knows it; null for a unit he has no reading of.
	var reading: KingReport.UnitReading = null


class SideOrder:
	extends OrderQuote
	var id := ""
	var label: Variant = ""
	## The regiment that carries it out for its side.
	var regiment := ""
	var reserved_gold := 0
	var cooldown_days := 0
	var effects_text: Variant = ""


class Line:
	extends RefCounted
	## The battle event's token, "" for a report.
	var token := ""
	var battle_id := -1
	var day := 0
	var received_day := -1
	## Messages or sentences, one a line.
	var lines: Array = []


## A man as a window shows him, with the two stats a duel turns on.
class Man:
	extends RefCounted
	var id := ""
	var name: Variant = ""
	var house := ""
	var portrait_id := ""
	var martial := 0
	var boldness := 0


## The battle's duel: who rode, which side won and which is the crown's, the fate and what it did.
class Duel:
	extends RefCounted
	var winner := ""
	var crown_side := ""
	var called_by := ""
	var refused_by := ""
	var lapsed := false
	var crown: Man = null
	var enemy: Man = null
	var fate := ""
	var effects: Array[Moved] = []
	## The king has yet to do his rite before the lines go forward.
	var rite_waits := false


## What the envoys' talk or a duel moved, and why.
class Moved:
	extends RefCounted
	var kind := ""
	## A unit's code or a person's id, by the kind.
	var who := ""
	var delta := 0.0
	var reason: Variant = ""


	static func of(row: Dictionary) -> Moved:
		var effect := Moved.new()
		effect.kind = String(row["kind"])
		effect.who = String(row.get("who", ""))
		effect.delta = float(row.get("delta", 0))
		effect.reason = row.get("reason", "")
		return effect


## How the envoys' talk ended (BattleEnvoysView.result).
class Talk:
	extends RefCounted
	## Whether terms were agreed, which ends the battle.
	var over := false
	var crown: Man = null
	var enemy: Man = null
	var said: Array = []
	var effects: Array[Moved] = []


## What the king did for his men (BattleRiteView.result).
class RiteDone:
	extends RefCounted
	var king: Man = null
	## The banneret, null for another rite.
	var man: Man = null
	var said: Variant = ""
	var effects: Array[Moved] = []


## A commander's word on the foe's tactic: the man, the arm he speaks of, the tactic he names and
## how sure he sounds (0 to 2).
class Hint:
	extends RefCounted
	var name: Variant = ""
	var portrait_id := ""
	var tactic := ""
	var arm := ""
	var sure := 0


## One battle's result as the crown has it: what it was told, the day it heard, and what was settled
## since.
class Result:
	extends RefCounted
	var told: KingReport.Told
	var received_day := 0
	var settlements: Array[KingReport.Settlement] = []
