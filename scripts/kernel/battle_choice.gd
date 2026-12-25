class_name BattleChoice
extends WordedRow
## An answer to something that happens in a battle: a row of data/battle/battle_event_choices.csv.

var event_id := ""
var choice_id := ""
var label := ""
var action := ""             ## what it orders, one of BattleRules.legal_actions
var gold := 0
var morale := 0
var power_permille := 1000   ## the unit's, for `duration_days`
var duration_days := 0
var effect := ""             ## what else it does (BattleEvents.__apply_special)
var amount := 0              ## the effect's
var score := 0               ## how a commander left to himself weighs it, with what he is:
var boldness := 0
var martial := 0
var compassion := 0
var effects_text := ""
var reason := ""
## Of a tunnel under a siege, whose trigger is not built.
var material := ""
var material_units := 0
var progress_loss := 0
var risk_permille := 0
var risk_text := ""


static func of(line: CsvLine) -> BattleChoice:
	var out := BattleChoice.new()
	out.event_id = line.text("event_id")
	out.choice_id = line.text("choice_id")
	out.label = line.text("label")
	out.action = line.text("action")
	out.gold = line.whole("gold")
	out.morale = line.whole("morale")
	out.power_permille = line.whole("power_permille")
	out.duration_days = line.whole("duration_days")
	out.effect = line.text("effect")
	out.amount = line.whole("amount")
	out.score = line.whole("score")
	out.boldness = line.whole("boldness")
	out.martial = line.whole("martial")
	out.compassion = line.whole("compassion")
	out.effects_text = line.text("effects_text")
	out.reason = line.text("reason")
	out.material = line.text("material")
	out.material_units = line.whole("material_units")
	out.progress_loss = line.whole("progress_loss")
	out.risk_permille = line.whole("risk_permille")
	out.risk_text = line.text("risk_text")
	return out


func named() -> Variant:
	return said("label", label)


func explained() -> Variant:
	return said("effects_text", effects_text)


func because() -> Variant:
	return said("reason", reason)
