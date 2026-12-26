class_name CrownProof
extends RefCounted
## What the story lets the king prove against somebody: a row of data/council/crown_proofs.csv
## (Punishments).

var person := ""
var requires := ""   ## TriggerDsl; he has the proof where it holds


static func of(line: CsvLine) -> CrownProof:
	var out := CrownProof.new()
	out.person = line.text("person")
	out.requires = line.text("requires")
	return out
