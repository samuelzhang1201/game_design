class_name ArmyFoeOrders
extends RefCounted
## The order rows that name an enemy, as ArmyOrderMenu lays them: Attack on a foe the crown sees,
## and Pursue and Retreat for units in a battle. A row is {label, tip, off, requests}: its words
## with what it costs, why it is off or what it does, and one request for each unit that can obey.
## Static; each takes the menu's session.

## The battle tasks offered here (behaviors.csv) -> the row's words and what it does.
const TASKS := {"pursue": ["order.foe.pursue.label", "order.foe.pursue.hint"],
	"retreat": ["order.foe.retreat.label", "order.foe.retreat.hint"]}


## Attack `foe` with `codes`.
static func attack(session: Session, codes: Array, foe: String) -> Dictionary:
	var params := {"foe": foe}
	var judged := codes.map(func(code: String) -> Dictionary:
		return {"request": ActionRequest.make("ARMY_MARCH", params.merged({"regiment": code})),
			"why": ArmyOrderChecks.refusal(session, false, "ARMY_MARCH", code, params),
			"gold": ActionValidators.fee_for(session.kernel.data, session.kernel.state, code)})
	return __row(session, Msg.make("order.foe.attack.label", {"regiment": foe}), Msg.make("order.foe.attack.hint"), judged)


## Pursue and Retreat for those of `codes` in a battle; [] when none is.
static func in_battle(session: Session, codes: Array) -> Array:
	var fighting := codes.filter(func(code: String) -> bool:
		return not BattleSystem.battle_of(session.kernel.state, code).is_empty())
	if fighting.is_empty():
		return []
	return TASKS.keys().map(func(task: String) -> Dictionary:
		return __row(session, Msg.make(TASKS[task][0]), Msg.make(TASKS[task][1]), fighting.map(func(code: String) -> Dictionary:
			var quote := BattlePresentation.task_quote(session.kernel.data, session.kernel.state, code, task)
			return {"request": ActionRequest.make(String(quote["action_code"]), quote["params"]),
				"why": quote["reason"], "gold": int(quote["filing_gold"]) + int(quote["courier_gold"])})))


static func __row(session: Session, label: Dictionary, hint: Dictionary, judged: Array) -> Dictionary:
	var able := judged.filter(func(j: Dictionary) -> bool: return Msg.is_ok(j["why"]))
	var data := session.kernel.data
	var state := session.kernel.state
	var gold := 0
	for j: Dictionary in (judged if able.is_empty() else able):
		gold += int(j["gold"])
	return {"label": Words.text(data, state, label if gold == 0 else Msg.make("order.foe.with_cost", {"order": label, "gold": gold})),
		"tip": Words.text(data, state, hint if not able.is_empty() else judged[0]["why"]),
		"off": able.is_empty(), "requests": able.map(func(j: Dictionary) -> ActionRequest: return j["request"])}
