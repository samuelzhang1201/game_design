class_name DuelFate
extends RefCounted
## What can befall the loser of a duel: a row of data/battle/duel_fates.csv.

const ALL: Array[String] = ["unhorsed", "wounded", "captured", "killed"]

var fate := ""
var weight := 0   ## its share of the draw


static func of(line: CsvLine) -> DuelFate:
	var out := DuelFate.new()
	out.fate = line.text("fate")
	if not out.fate in ALL:
		line.wrong("fate", "is none of " + ", ".join(ALL))
	out.weight = line.whole("weight")
	if out.weight < 0:
		line.wrong("weight", "is below 0")
	return out
