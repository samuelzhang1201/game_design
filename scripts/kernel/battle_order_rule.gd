class_name BattleOrderRule
extends WordedRow
## What an order to a side of a battle does: a row of data/battle/orders.csv. A blank one changes
## nothing.

## How a unit is being fought this day (its combat context's kind): the words battle.phase.<kind>.
const PHASES := ["melee", "shock", "ranged", "pursuit", "withdrawal"]

var kind := ""
var label := ""
var reserve_gold_per_1000 := 0           ## what a reward costs for a thousand men
var morale_gain := 0
var king_morale_bonus := 0               ## more where the king is present
var cooldown_days := 0
var attack_permille := 1000
var defence_permille := 1000
var extra_supply_permille := 0           ## of a day's food, over it
var morale_decay_permille := 1000
var inspire_duration_days := 0
var inspire_morale_decay_permille := 1000


static func of(line: CsvLine) -> BattleOrderRule:
	var out := BattleOrderRule.new()
	out.kind = line.text("kind")
	out.label = line.text("label")
	out.reserve_gold_per_1000 = line.whole("reserve_gold_per_1000")
	out.morale_gain = line.whole("morale_gain")
	out.king_morale_bonus = line.whole("king_morale_bonus")
	out.cooldown_days = line.whole("cooldown_days")
	out.attack_permille = line.whole("attack_permille")
	out.defence_permille = line.whole("defence_permille")
	out.extra_supply_permille = line.whole("extra_supply_permille")
	out.morale_decay_permille = line.whole("morale_decay_permille")
	out.inspire_duration_days = line.whole("inspire_duration_days")
	out.inspire_morale_decay_permille = line.whole("inspire_morale_decay_permille")
	return out


func named() -> Variant:
	return said("label", label)


## What a side or a unit does, by its label: a battle order's, a unit task's, or how it is being fought.
static func word(repo: DataRepository, action: String) -> Variant:
	if action in PHASES:
		return Msg.make("battle.phase." + action)
	if repo.battle_orders.has(action):
		return repo.battle_orders[action].named()
	return repo.battle_behaviors[action].named() if repo.battle_behaviors.has(action) else action
