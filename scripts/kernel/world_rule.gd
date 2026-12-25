class_name WorldRule
extends RefCounted
## A claim no one at this court believes, whatever its teller: a row of data/intel/world_rules.csv
## (WorldRules).

var rule_code := ""
var kind := ""                    ## "magnitude" (a number out of bounds), else by the words of the claim
var claim_type := ""              ## the claims it judges, "" for all
var pattern: Array[String] = []   ## any of these in the claim, in lower case
var bound_min := 0.0
var bound_max := 0.0
var verdict := ""
var notes := ""                   ## why, as the belief's reason gives it


static func of(line: CsvLine) -> WorldRule:
	var out := WorldRule.new()
	out.rule_code = line.text("rule_code")
	out.kind = line.text("kind")
	out.claim_type = line.text("claim_type")
	for words in line.text("pattern").split("|", false):
		if words.strip_edges() != "":
			out.pattern.append(words)
	out.bound_min = line.number("bound_min")
	out.bound_max = line.number("bound_max")
	out.verdict = line.text("verdict")
	out.notes = line.text("notes")
	return out


## Whether it speaks of this claim. `lowered`: the claim's words in lower case.
func covers(claimed: String, lowered: String, magnitude: float) -> bool:
	if kind == "magnitude":
		return claim_type == claimed and (magnitude < bound_min or magnitude > bound_max)
	if claim_type != "" and claim_type != claimed:
		return false
	return pattern.any(func(words: String) -> bool: return lowered.contains(words))
