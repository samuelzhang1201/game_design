class_name DecisionView
extends RefCounted
## The question a battle has for the king, as its window is told it (BattlePresentation.decision).
## Each kind of question is a class of its own.

var token := ""
var kind := ""
var battle_id := -1
## The answer given, "" while it waits.
var selected := ""


## The lines meet: the notice is read and the battle goes on.
class Encounter:
	extends DecisionView


## A battle event (BattleEvents): its scene and the authored choices.
class Event:
	extends DecisionView
	var event_id := ""
	## A data title, or a message.
	var title: Variant = ""
	var scene: Variant = ""
	var art_key := ""
	var options: Array[Option] = []


class Option:
	extends RefCounted
	var id := ""
	var label: Variant = ""
	var gold := 0
	## Why it cannot be chosen, "" when it can.
	var reason: Variant = ""
	var effects_text: Variant = ""
	var legal := true


## A step of the parley (BattleParley): the envoys', the champions', then the king's rite.
class Called:
	extends DecisionView
	var step := ""
	var place: Variant = ""
	var place_pack := Vector2.ZERO
	## The one who speaks or calls for the enemy; null while he has not.
	var enemy: BattleView.Man = null


## Who rides for the crown.
class Parley:
	extends Called
	var options: Array[Champion] = []


class Champion:
	extends RefCounted
	var choice := ""
	## What refusing or sending him costs, as messages.
	var price: Array = []
	## Null for an answer that sends nobody.
	var man: BattleView.Man = null
	var odds_word: Variant = ""
	var worst: Variant = ""


## The envoys between the lines (BattleEnvoysView.asked). What the enemy will take is never told.
class Envoys:
	extends Called
	var crown: BattleView.Man = null
	var said: Array = []
	var options: Array[EnvoyAnswer] = []
	## The agreements the law settles (BattleRules.summary).
	var customs: Variant = ""


class EnvoyAnswer:
	extends RefCounted
	var choice := ""
	var label: Variant = ""
	var detail: Variant = ""
	var price: Array = []


## The one thing the king may do for his men (BattleRiteView.asked).
class Rite:
	extends Called
	var king: BattleView.Man = null
	var options: Array[RiteAnswer] = []


class RiteAnswer:
	extends RefCounted
	var choice := ""
	var gains: Array = []
	var price: Array = []
	## The man it raises to banneret, null for any other.
	var man: BattleView.Man = null
	## Why it is barred, a message; Msg.ok() when it is not.
	var refused: Variant = Msg.ok()


## The choice of tactics (BattleTacticChoice): each of the king's units that has one. What the foe
## has truly chosen is told nowhere here.
class Tactics:
	extends DecisionView
	## Half way from the field to his line, where a camera sees both and his nearer.
	var place_pack := Vector2.ZERO
	var units: Array[TacticUnit] = []
	## His commander's word on one unit of the foe, null for none.
	var hint: BattleView.Hint = null


class TacticUnit:
	extends RefCounted
	var code := ""
	var label: Variant = ""
	var arm := ""
	var line := -1
	var file := 0
	## What its commander would do.
	var pick := ""
	var options: Array[TacticOption] = []


## A tactic of a unit's arm: why it cannot be taken, what it is worth, and which it beats and loses
## to. BattleTacticChoice.options fills the first two.
class TacticOption:
	extends RefCounted
	var tactic := ""
	var reason: Variant = Msg.ok()
	var stance := ""
	var attack_permille := 0
	var defence_permille := 0
	var flanked_permille := 0
	var strong: Array[String] = []
	var weak: Array[String] = []
