class_name SuggestionGenerator
extends RefCounted

var data: DataRepository
var actions: ActionSystem

func _init(d: DataRepository, a: ActionSystem) -> void:
	data = d
	actions = a

## Each suggestion carries its `source`: "concern" when a scanned concern
## raised the topic this tick, "standing" for the always-available menu
## fillers. The conversation stage offers only concern-driven suggestions as
## reply options (no default options for topics
## nobody raised); the court order bar shows both.
func generate(state: GameState, concerns: Array) -> Array:
	var out: Array = []
	for concern in concerns:
		for cand in _candidates_for(concern, state):
			if out.size() >= 3:
				break
			if Msg.is_ok(actions.validate(cand["request"], state)) and not _duplicate(out, cand):
				cand["source"] = "concern"
				out.append(cand)
	for cand in _standing_menu(state):
		if out.size() >= 3:
			break
		if out.size() < 2 and Msg.is_ok(actions.validate(cand["request"], state)) and not _duplicate(out, cand):
			cand["source"] = "standing"
			out.append(cand)
	return out

## One suggestion an order: two laws are two orders, and an order against two
## factions is two; one law twice (easing and raising the tax) is one.
func _duplicate(out: Array, cand: Dictionary) -> bool:
	for s in out:
		if _order_key(s["request"]) == _order_key(cand["request"]):
			return true
	return false

func _order_key(req: ActionRequest) -> String:
	return req.action_code + ":" + str(req.params.get("law", req.params.get("faction", "")))

## A LAW_SET suggestion from the decreed value: a range law's `step` (+1 or
## -1) clamped to its range, or a choice's `value`. [] when it would change
## nothing (the law already stands there), so no suggestion re-sends a decree.
func _law_sug(state: GameState, seat: String, law: String, step: int, value: String,
		pitch_key: String) -> Array:
	var d := LawSystem.def(data, law)
	if d.is_empty():
		return []
	var now := LawSystem.decreed(data, state, law)
	var to := value
	if String(d["kind"]) == "range":
		to = str(clampi(int(now) + step, int(d["values"][0]), int(d["values"][1])))
	if to == now:
		return []
	return [_sug(seat, ActionRequest.make(LawSystem.ACTION, {"law": law, "value": to}), pitch_key)]

## A suggestion; its tradeoff is the pitch's line order.tradeoff.<pitch_key>, with `said` for its params.
func _sug(seat: String, req: ActionRequest, pitch_key: String, said: Dictionary = {}) -> Dictionary:
	return {"seat": seat, "request": req, "pitch_key": pitch_key, "tradeoff": Msg.make("order.tradeoff." + pitch_key, said)}


## The cheapest order against a faction that the crown can give now: the member who costs
## least to buy away, else half of what it asks, else all of it. [] when there is none.
func _faction_sug(state: GameState, seat: String, faction: String) -> Array:
	var bought: Array = []
	var granted: Array = []
	for order: Dictionary in FactionOrders.offers(data, state, faction):
		var request := ActionRequest.make(String(order["action_code"]), order["params"])
		if not Msg.is_ok(actions.validate(request, state)):
			continue
		if request.action_code == FactionOrders.SPLIT:
			bought.append(request)
		elif request.params["terms"] == FactionOrders.PART:
			granted.push_front(request)
		else:
			granted.append(request)
	var label: Variant = DataRepository.authored(data.factions[faction], "label")
	if not bought.is_empty():
		var price := func(request: ActionRequest) -> int:
			return FactionOrders.price_of(data, state, faction, String(request.params["character"]))
		bought.sort_custom(func(a: ActionRequest, b: ActionRequest) -> bool:
			return price.call(a) < price.call(b) if price.call(a) != price.call(b) else a.params["character"] < b.params["character"])
		return [_sug(seat, bought[0], "faction_split", {"character": String(bought[0].params["character"]),
			"gold": MapRegiments.grouped(price.call(bought[0])), "faction": label})]
	if granted.is_empty():
		return []
	var decree := FactionOrders.decree_of(data, state, granted[0].params)
	return [_sug(seat, granted[0], "faction_" + String(granted[0].params["terms"]),
		{"law_label": String(decree["law"]), "value_word": String(decree["value"]), "faction": label})]

func _candidates_for(concern: Dictionary, state: GameState) -> Array:
	match concern["metric"]:
		"grain":
			return _law_sug(state, "steward", "grain_ration", 0, "ration",
					"grain_ration") + [
				_sug("steward", ActionRequest.make("BUILD_ECONOMIC", {"project": "granary"}),
					"build_granary"),
			]
		"treasury":
			return _law_sug(state, "steward", "tax_rate", 1, "",
					"raise_tax") \
				+ _law_sug(state, "steward", "church_policy", 0, "tithe",
					"tithe_church")
		"unrest":
			return _law_sug(state, "chancellor", "tax_rate", -1, "",
					"ease_tax") \
				+ _law_sug(state, "chancellor", "justice_severity", 1, "",
					"harsh_justice")
		"church_opinion":
			return _law_sug(state, "chaplain", "church_policy", 0, "endow",
				"endow_church")
		"army_quality":
			return [_sug("marshal", ActionRequest.make("LEVY_RAISE"),
				"raise_levies")]
		"legitimacy":
			return [_sug("spymaster", ActionRequest.make("SPY_MISSION", {"target": "rumors"}),
				"quiet_rumors")]
		"faction":
			return _faction_sug(state, String(concern["seat"]), String(concern["faction"]))
	return []

func _standing_menu(state: GameState) -> Array:
	return [
		_sug("marshal", ActionRequest.make("LEVY_RAISE"),
			"raise_levies"),
		_sug("steward", ActionRequest.make("BUILD_ECONOMIC", {"project": "road"}),
			"build_road"),
	] + _law_sug(state, "chaplain", "church_policy", 0, "endow",
		"endow_church")
