class_name WorldRules
extends RefCounted
## The deterministic impossibility floor. Whatever plausibility a model
## returns, a claim matching an `impossible` rule is worth nothing. Pure, no
## RNG, no Nodes: the one part of credibility a player cannot argue with,
## because no model is consulted.

## The code of the first rule that makes `said` impossible, "" when none does.
static func broken_by(data: DataRepository, said: Statement) -> String:
	var lowered := said.text.to_lower()
	for rule: WorldRule in data.world_rules.values():
		if rule.verdict == "impossible" and rule.covers(said.claim_type, lowered, said.magnitude):
			return rule.rule_code
	return ""
