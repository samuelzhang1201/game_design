class_name AuthoredTie
extends WordedRow
## A tie the story starts with: a row of data/council/relationships.csv. What it becomes in
## play is the state's (Tie, made from this by RelationshipGraph).

var from_id := ""
var to_id := ""
var rel_type := ""
var sentiment := 0              ## what from_id feels for to_id, -100..100
var authored_reason := ""       ## reason as written: it may name a kingdom by its part
var reason := ""


static func of(line: CsvLine) -> AuthoredTie:
	var out := AuthoredTie.new()
	out.from_id = line.text("from_id")
	out.to_id = line.text("to_id")
	out.rel_type = line.text("rel_type")
	out.sentiment = line.whole("sentiment")
	out.authored_reason = line.text("reason")
	out.reason = out.authored_reason
	return out


func why() -> Variant:
	return said("reason", reason)


## Names the loaded pack's kingdoms in the reason.
func settle_in(repo: DataRepository) -> void:
	reason = repo.fill_realms(authored_reason)
