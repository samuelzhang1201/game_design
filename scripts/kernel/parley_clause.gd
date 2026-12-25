class_name ParleyClause
extends WordedRow
## A clause two sides can agree on before a battle: a row of data/battle/parley_clauses.csv.

var clause := ""
var label := ""
var law := ""      ## the law that says what a side proposes
var scope := ""
var policies: Dictionary[String, String] = {}   ## the law's value -> what it proposes


static func of(line: CsvLine) -> ParleyClause:
	var out := ParleyClause.new()
	out.clause = line.text("clause")
	out.label = line.text("label")
	out.law = line.text("law")
	out.scope = line.text("scope")
	for pair in line.parts("policy_map"):
		var at := pair.split(":")
		if at.size() != 2:
			line.wrong("policy_map", "is not a list of value:policy")
			break
		out.policies[at[0]] = at[1]
	return out


func named() -> Variant:
	return said("label", label)
