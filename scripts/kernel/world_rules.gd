class_name WorldRules
extends RefCounted
## The deterministic impossibility floor. Whatever plausibility a model
## returns, a claim matching an `impossible` rule is worth nothing. Pure, no
## RNG, no Nodes: the one part of credibility a player cannot argue with,
## because no model is consulted.

## The code of the first rule that makes `said` impossible, "" when none does.
static func broken_by(data: DataRepository, said: Statement) -> String:
	var lowered := said.text.to_lower()
	for code: String in data.world_rules:
		var row: Dictionary = data.world_rules[code]
		if String(row["verdict"]) == "impossible" and _matches(row, said.claim_type, lowered, said.magnitude):
			return code
	return ""

static func _matches(row: Dictionary, claim_type: String, lowered_text: String,
		magnitude: float) -> bool:
	var kind := String(row["kind"])
	if kind == "magnitude":
		if String(row.get("claim_type", "")) != claim_type:
			return false
		return magnitude < float(row["bound_min"]) or magnitude > float(row["bound_max"])
	# ontology and era rules match on substrings of the claim text.
	var row_type := String(row.get("claim_type", ""))
	if row_type != "" and row_type != claim_type:
		return false
	for needle in String(row.get("pattern", "")).split("|", false):
		if String(needle).strip_edges() != "" and lowered_text.contains(String(needle)):
			return true
	return false
