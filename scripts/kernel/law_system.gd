class_name LawSystem
extends RefCounted
## The laws: data-driven rules the crown decrees and each place follows. This file holds what a law is,
## what the crown has decreed, what a province follows and the state's seeding. What a camp or a unit
## follows is CampLaws'; the order LAW_SET, its couriers and their arrival, LawDecrees'.
##
## A law's value is always a String ("on", a choice's name, a range's digits),
## stored that way in every state map; `number` gives a range's int.
## State: `GameState.law_decree` (what the crown decreed), `law_in_force` (what
## each place or unit follows), `law_cooldown`. A place with no entry follows
## the law's default.


## Publish the law scopes prepared on an atomic military transaction.
static func commit_scopes(state: GameState, candidate: GameState) -> void:
	state.law_in_force = candidate.law_in_force

## Organization changes inherit delivered law versions without issuing a
## new decree or replaying its effects. Every child's entry is independent.
static func inherit_unit_scopes(state: GameState, source: String, children: Array) -> void:
	var key := LawsHeld.UNIT_PREFIX + source
	if not state.law_in_force.has(key):
		return
	for child: String in children:
		state.law_in_force[LawsHeld.UNIT_PREFIX + child] = state.law_in_force[key].clone()

## The three laws that mirror a realm-wide metric: law -> metric key. The
## metric is the law's initial value and its display mirror.
const METRIC_OF := {"tax_rate": "tax_rate", "tariff_rate": "tariff_rate", "grain_ration": "grain_ration"}

## A law; null for a code that is none.
static func def(repo: DataRepository, law: String) -> LawRule:
	return repo.laws.get(law)

## The laws on one page (economy | politics | military), in file order.
static func codes_on(repo: DataRepository, tab: String) -> Array:
	var out: Array = []
	for code in repo.laws:
		if repo.laws[code].tab == tab:
			out.append(code)
	return out

## The value a metric stands for, as the law's String: the rates are their
## whole digits, the grain ration is `ration` above zero and `market` at zero.
static func metric_value(law: String, state: GameState, fallback: String) -> String:
	if not METRIC_OF.has(law) or not state.metrics.has(String(METRIC_OF[law])):
		return fallback
	var m: float = state.metrics[String(METRIC_OF[law])]
	if law == "grain_ration":
		return "ration" if m > 0.0 else "market"
	return str(int(m))

## What the crown has decreed. With no law state at all (a hand-built test
## state) the metric stands in; a law with no entry reads its default.
static func decreed(repo: DataRepository, state: GameState, law: String) -> String:
	var d := def(repo, law)
	if d == null:
		return ""
	if state.law_decree.has(law):
		return state.law_decree[law].value
	if state.law_decree.is_empty():
		return metric_value(law, state, d.default_value)
	return d.default_value


## The value of a province's law in force there: the place's own entry, else what `standing` gives.
## A camp law is read by CampLaws.value.
static func value(repo: DataRepository, state: GameState, law: String, province: String) -> String:
	return standing(repo, state, law, LawsHeld.at(state, LawsHeld.PROVINCE_PREFIX + province, law))


## What a place follows whose own entry is `entry`: the entry's value; with none (a province annexed
## after the start, a unit no courier has reached) the law's default, and the metric when the law state
## is empty. A repository without the law (a hand-built test one) reads the metric, else "".
static func standing(repo: DataRepository, state: GameState, law: String, entry: LawVersion) -> String:
	if entry != null:
		return entry.value
	var d := def(repo, law)
	if d == null:
		return metric_value(law, state, "")
	return metric_value(law, state, d.default_value) if state.law_decree.is_empty() else d.default_value


## A value as a number: a range's own int; a toggle 0 or 1 (its second name is
## "on"); a choice its index among the allowed names. With no such law
## (a hand-built repository) whole digits are their int, anything else 0.
static func as_number(repo: DataRepository, law: String, text: String) -> int:
	var d := def(repo, law)
	if d == null:
		return int(text) if text.is_valid_int() else 0
	if d.is_range():
		return int(text)
	return maxi(d.options.find(text), 0)

## `value` as a number.
static func number(repo: DataRepository, state: GameState, law: String, scope_code: String) -> int:
	return as_number(repo, law, value(repo, state, law, scope_code))


## Seed the laws at a new reign: every law decreed at its default (the three
## metric-mirrored ones at the metric's value), every province the realm holds
## following the decree. Military laws start with no in-force entry; every
## unit reads the default.
static func seed(repo: DataRepository, state: GameState) -> void:
	state.law_decree.clear()
	state.law_in_force.clear()
	state.law_cooldown = {}
	for law in repo.laws:
		state.law_decree[law] = LawDecree.new(metric_value(law, state, repo.laws[law].default_value))
	for code: String in state.foes:
		var received_laws: Dictionary[String, LawVersion] = {}
		for law in repo.laws:
			if repo.laws[law].for_camps:
				received_laws[law] = LawVersion.new(repo.laws[law].default_value)
		Regiment.edit_of(state, code).received_laws = received_laws
	for code: String in MapOwnership.provinces_of(repo, state, repo.resolve_realm("player_realm")):
		var entry: Dictionary[String, LawVersion] = {}
		for law in repo.laws:
			if not repo.laws[law].for_camps:
				entry[law] = LawVersion.new(state.law_decree[law].value)
		state.law_in_force[LawsHeld.PROVINCE_PREFIX + code] = LawsHeld.new(entry)

## Seed only a state that has no laws yet (the kernel's load_campaign: a save from
## before the laws; its decreed values come from the metrics).
static func ensure(repo: DataRepository, state: GameState) -> void:
	if state.law_decree.is_empty():
		LawSystem.seed(repo, state)


## A value as the law's String: a whole number (or a float that is one) its
## digits, anything else its text.
static func value_text(raw: Variant) -> String:
	if raw is int:
		return str(raw)
	if raw is float and is_equal_approx(float(raw), roundf(float(raw))):
		return str(int(roundf(float(raw))))
	return str(raw).strip_edges()


## A param as the law's own value: `value_text`, and a range's whole number
## in its plain digits ("06" and "+6" are "6"), so the stored value is one
## spelling and an unchanged value reads as unchanged.
static func canonical(repo: DataRepository, law: String, raw: Variant) -> String:
	var text := value_text(raw)
	var d := def(repo, law)
	if d != null and d.is_range() and text.is_valid_int():
		return str(int(text))
	return text


## Whether `text` is one of the law's values: a range's whole number inside
## its bounds, a toggle's or a choice's name.
static func allowed(repo: DataRepository, law: String, text: String) -> bool:
	var d := def(repo, law)
	return d != null and d.allows(text)


## The metric a law mirrors, set to the decreed value.
static func mirror(state: GameState, law: String, val: String) -> void:
	if METRIC_OF.has(law):
		state.metrics[String(METRIC_OF[law])] = (1.0 if val == "ration" else 0.0) \
			if law == "grain_ration" else float(int(val))
