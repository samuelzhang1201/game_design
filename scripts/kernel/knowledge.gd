class_name KnowledgeBase
extends RefCounted
## Facts and who knows them (KnownFact, in GameState.knowledge by its code). Knowledge is
## per-character: a secret exists as one fact and those who know it, never as a copy per person.
## Deterministic, no RNG, no Nodes.

const ALL_KNOWERS := "ALL"


## Builds the starting knowledge from data/intel/facts.csv. The ALL sentinel in
## initial_knowers seeds a fact to every character in the roster.
static func init_from_data(data: DataRepository, state: GameState) -> Dictionary[String, KnownFact]:
	var out: Dictionary[String, KnownFact] = {}
	for row in data.facts:
		var fact := KnownFact.new(String(row["kind"]), Statement.new(String(row["claim_type"]), String(row["subject"]),
			String(row["text"]), String(row["truth"]).to_lower() == "true"))
		var raw := String(row.get("initial_knowers", ""))
		for id: String in state.characters.keys() if raw == ALL_KNOWERS else Array(raw.split("|", false)):
			if state.characters.has(id):
				fact.learn(id, float(row.get("base_credibility", 50)))
		out[String(row["fact_code"])] = fact
	return out


## A save from before some of data/intel/facts.csv: each fact it lacks, as a new
## reign holds it. The facts it has stay as they are.
static func ensure(data: DataRepository, state: GameState) -> void:
	state.knowledge.merge(init_from_data(data, state))


static func knows(state: GameState, char_id: String, fact_code: String) -> bool:
	return state.knowledge.has(fact_code) and state.knowledge[fact_code].is_known_to(char_id)


## This character's credibility for a fact; 0.0 when they do not know it.
static func credibility_of(state: GameState, char_id: String, fact_code: String) -> float:
	return state.knowledge[fact_code].credibility[char_id] if knows(state, char_id, fact_code) else 0.0


## Teaches a character a fact at a credibility; one who knows it holds it at the new one.
static func learn(state: GameState, char_id: String, fact_code: String, credibility: float) -> void:
	if state.knowledge.has(fact_code):
		(StateRecord.edit(state.knowledge, fact_code) as KnownFact).learn(char_id, credibility)


## Reverses learn(): the character no longer knows this fact. A no-op when
## they never knew it or the fact does not exist (a caught lie stops being
## knowledge — the listener cannot simultaneously hold the lie and the truth
## that exposed it).
static func unlearn(state: GameState, char_id: String, fact_code: String) -> void:
	if knows(state, char_id, fact_code):
		(StateRecord.edit(state.knowledge, fact_code) as KnownFact).unlearn(char_id)


## Adds a fact of the reign's own (the reckoning's betrayals, what a believed claim becomes).
## Nobody knows it until learn() is called.
static func add_fact(state: GameState, fact_code: String, fact: KnownFact) -> void:
	state.knowledge[fact_code] = fact


## Every fact this character knows, by its code, in code order. Read only.
static func known_facts(state: GameState, char_id: String) -> Dictionary[String, KnownFact]:
	var codes := state.knowledge.keys()
	codes.sort()
	var out: Dictionary[String, KnownFact] = {}
	for code: String in codes:
		if knows(state, char_id, code):
			out[code] = state.knowledge[code]
	return out


## Prompt-ready recap of what this character knows and how firmly they hold
## it, for their LLM persona sheet, so a minister can speak of the
## secrets they know. Confidence phrasing comes from the character's OWN
## credibility for each fact — never from the kernel's hidden truth flag,
## which must stay invisible to the model (a believed lie reads exactly like
## knowledge here; that is the point).
static func describe_for(data: DataRepository, state: GameState, char_id: String) -> String:
	var lines: Array = []
	for fact: KnownFact in known_facts(state, char_id).values():
		var cred := fact.credibility[char_id]
		var opener := "You know"
		if cred < data.bal("knowledge_doubt_threshold"):
			opener = "You have heard, though you doubt it"
		elif cred < data.bal("knowledge_sure_threshold"):
			opener = "You believe"
		var marker := ""
		match fact.kind:
			KnownFact.SECRET:
				marker = " (a secret — do not reveal it lightly)"
			KnownFact.RUMOUR:
				marker = " (hearsay)"
		lines.append("%s: %s%s" % [opener, fact.said.text, marker])
	return "\n".join(lines)


## The known facts that speak of the same thing as `said` — the corroboration lookup used by Belief.
static func facts_about(state: GameState, char_id: String, said: Statement) -> Dictionary[String, KnownFact]:
	var out := known_facts(state, char_id)
	for code: String in out.keys():
		if not out[code].said.is_about_same(said):
			out.erase(code)
	return out
