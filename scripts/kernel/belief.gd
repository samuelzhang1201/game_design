class_name Belief
extends RefCounted
## Turns an externally supplied plausibility into this listener's belief.
## The model may judge how credible a claim sounds in the abstract; who is
## speaking, who is listening, and what they already know are kernel
## business, so relationship maths stays testable and a model can never
## adjudicate its own trust with the player.
##
## Pure and deterministic: no RNG, no Nodes, no state mutation.

## How far a listener believes what they were told.
class Score:
	extends RefCounted

	var belief := 0.0  ## 0..100
	var rule_code := ""  ## the rule of the world that makes it impossible, "" for none
	var corroboration := 0
	var reason := ""


## `plausibility`: 0..100 from the judge (or a test).
static func score(data: DataRepository, state: GameState, listener: String,
		speaker: String, said: Statement, plausibility: float) -> Score:
	var out := Score.new()
	out.rule_code = WorldRules.broken_by(data, said)
	if out.rule_code != "":
		out.reason = "impossible on its face: " + String(data.world_rules[out.rule_code].get("notes", ""))
		return out
	var trust := SourceTrust.get_trust(data, state, speaker, listener)
	out.corroboration = _corroboration(state, listener, speaker, said)
	out.belief = clampf(plausibility * (trust / 100.0) + _trait_modifier(data, state, listener)
		+ float(out.corroboration) * data.bal("belief_corroboration_bonus"), 0.0, 100.0)
	out.reason = "plausibility %d, trust %d, corroboration %d" % [int(plausibility), int(trust), out.corroboration]
	return out

## Net count of the listener's known facts about the same thing
## that did not come from this same speaker: +1 each when their truth agrees
## with the claim, -1 each when it does not. A speaker's own earlier claims on
## the same subject are excluded — corroboration must come from an independent
## source, or a speaker could corroborate himself by repetition.
static func _corroboration(state: GameState, listener: String, speaker: String, said: Statement) -> int:
	var net := 0
	for fact: KnownFact in KnowledgeBase.facts_about(state, listener, said).values():
		if fact.source != speaker:
			net += 1 if fact.said.truth == said.truth else -1
	return net

static func _trait_modifier(data: DataRepository, state: GameState, listener: String) -> float:
	if not state.characters.has(listener):
		return 0.0
	var c: Character = state.characters[listener]
	var mod := 0.0
	if "paranoid" in c.traits:
		mod += data.bal("belief_trait_paranoid")
	if "trusting" in c.traits:
		mod += data.bal("belief_trait_trusting")
	return mod
