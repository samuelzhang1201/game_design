class_name AuthoredFact
extends RefCounted
## A fact the story starts with: a row of data/intel/facts.csv. Who knows it in play is the
## state's (KnownFact, made from this by KnowledgeBase).

## initial_knowers of a fact that everybody knows from the start.
const ALL_KNOWERS := "ALL"

var fact_code := ""
var kind := ""
var claim_type := ""
var subject_slot := ""          ## subject as written: a kingdom by its part, or a topic
var subject := ""
var authored_text := ""         ## text as written, likewise
var text := ""
var truth := false
var base_credibility := 0       ## how far a starting knower believes it
var everyone := false           ## initial_knowers is ALL_KNOWERS
var knowers: Array[String] = [] ## else these


static func of(line: CsvLine) -> AuthoredFact:
	var out := AuthoredFact.new()
	out.fact_code = line.text("fact_code")
	out.kind = line.text("kind")
	out.claim_type = line.text("claim_type")
	out.subject_slot = line.text("subject")
	out.subject = out.subject_slot
	out.authored_text = line.text("text")
	out.text = out.authored_text
	var truth_word := line.text("truth")
	if truth_word != "true" and truth_word != "false":
		line.wrong("truth", "\"%s\" is neither true nor false" % truth_word)
	out.truth = truth_word == "true"
	out.base_credibility = line.whole("base_credibility")
	out.everyone = line.text("initial_knowers") == ALL_KNOWERS
	if not out.everyone:
		out.knowers = line.parts("initial_knowers")
	return out


## Gives the subject the kingdom that plays its part in the pack being loaded, and the text its
## name.
func settle_in(repo: DataRepository) -> void:
	subject = repo.resolve_realm(subject_slot)
	text = repo.fill_realms(authored_text)
