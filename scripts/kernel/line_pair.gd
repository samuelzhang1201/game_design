class_name LinePair
extends StateRecord
## One fight of a battle's day (BattlePairs): the two blocks on a file, who falls on their
## flanks and who shoots into them, and, once it is resolved, what came of it (`outcome`).
## `kind` is "line" for blocks hand to hand, else the blow that reaches them
## (BattlePairs.struck). A StateRecord.

const ALWAYS: Array[String] = ["kind", "file", "att", "def", "att_flank", "def_flank", "att_shots",
	"def_shots"]
const FLAT: Array[String] = ["outcome"]

var kind := "line"
var file := 0
var att := ""
var def := ""
var att_flank: Array[String] = []
var def_flank: Array[String] = []
var att_shots: Array[String] = []
var def_shots: Array[String] = []
var outcome: Outcome = null   ## null until it is resolved


## What a resolved fight came to: the powers, the draw, its tier and what each unit in it takes.
class Outcome:
	extends StateRecord
	const ALWAYS: Array[String] = ["att_power", "def_power", "odds", "roll", "eff", "tier",
		"loss_permille", "morale", "wounded_share_permille"]
	var att_power := 0
	var def_power := 0
	var odds := 0
	var roll := 0
	var eff := 0
	var tier := ""
	var loss_permille: Dictionary = {}   ## {unit: permille of its men}
	var morale: Dictionary = {}          ## {unit: morale points}
	var wounded_share_permille := 0

	func _always() -> Array[String]:
		return ALWAYS


func _always() -> Array[String]:
	return ALWAYS


func _flat() -> Array[String]:
	return FLAT


func _new_part(_field: String) -> StateRecord:
	return Outcome.new()


static func from_dict(d: Dictionary) -> LinePair:
	var p := LinePair.new()
	p.read(d)
	return p
