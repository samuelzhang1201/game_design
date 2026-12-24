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

## One suggestion an order: two laws are two orders, one law twice (easing
## and raising the tax) is one.
func _duplicate(out: Array, cand: Dictionary) -> bool:
	for s in out:
		if _order_key(s["request"]) == _order_key(cand["request"]):
			return true
	return false

func _order_key(req: ActionRequest) -> String:
	return req.action_code + ":" + str(req.params.get("law", "")) + ":" + req.target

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

## One suggestion a candidate for the empty chair.
func _recruits(state: GameState, speaker: String, seat: String) -> Array:
	var out: Array = []
	for person: String in CourtRecruitment.open_candidates(data, state, seat):
		var sug := _sug(speaker, ActionRequest.make(CourtRecruitment.ACTION, {"seat": seat}, person), "recruit")
		sug["tradeoff"] = Msg.make("order.tradeoff.recruit", {"character": person})
		out.append(sug)
	return out

## A suggestion; its tradeoff is the pitch's line order.tradeoff.<pitch_key>.
func _sug(seat: String, req: ActionRequest, pitch_key: String) -> Dictionary:
	return {"seat": seat, "request": req, "pitch_key": pitch_key, "tradeoff": Msg.make("order.tradeoff." + pitch_key)}

func _candidates_for(concern: Dictionary, state: GameState) -> Array:
	match concern["metric"]:
		"seat_vacant":
			return _recruits(state, String(concern["seat"]), String(concern["vacant"]))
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
	return []

func _standing_menu(state: GameState) -> Array:
	return [
		_sug("marshal", ActionRequest.make("LEVY_RAISE"),
			"raise_levies"),
		_sug("steward", ActionRequest.make("BUILD_ECONOMIC", {"project": "road"}),
			"build_road"),
	] + _law_sug(state, "chaplain", "church_policy", 0, "endow",
		"endow_church")
