class_name PromptBuilder
extends RefCounted

## How the court speaks, asked of every line the model writes (I18N.md §4, "The English voice").
const PLAIN_WORDS := "Use plain, modern, everyday words that a player understands at first sight: no archaic words, forms or word order."

## One role's full persona sheet for an LLM context window: identity,
## numeric attributes, skills, traits, and their live 1-hop relationship
## graph (design: role_player.md §LLM context contract). The model roleplays
## from this; it never decides state — it only picks among kernel-legal
## options and writes dialogue.
static func persona_context(id: String, state: GameState, data: DataRepository) -> String:
	if not state.characters.has(id):
		return ""
	var c: Character = state.characters[id]
	var trait_labels: Array = []
	for t in c.traits:
		trait_labels.append(data.traits[t].label if data.traits.has(t) else String(t))
	var attrs: Array = []
	for a in ["ambition","loyalty","integrity","boldness","piety","compassion",
			"vanity","temper","pragmatism","health","wealth","prestige","influence"]:
		if c.attributes.has(a):
			attrs.append("%s %d" % [a, int(c.attributes[a])])
	var skills: Array = []
	for sk in c.skills:
		skills.append("%s %d/20" % [String(sk).trim_prefix("sk_"), int(c.skills[sk])])
	var station := c.seat if c.seat != "" else c.category
	var lines := "%s — %s%s%s%s." % [c.display_name, station,
		(", House " + c.family_name) if c.family_name != "" else "",
		(", of " + c.kingdom) if c.kingdom != "" else "",
		(", age %d" % int(c.attributes["age"])) if c.attributes.has("age") else ""]
	lines += "\nAttributes (0-100): " + ", ".join(attrs) + "."
	lines += "\nSkills: " + ", ".join(skills) + "."
	lines += "\nTraits: " + ", ".join(trait_labels) + "."
	lines += "\nOpinion of the ruler: %d." % c.opinion
	# The dossier's own lines, in the player's language as what was said is.
	var rels := Words.each(data, state, RelationshipGraph.ties_for(state, id))
	if not rels.is_empty():
		lines += "\nRelationships:\n" + "\n".join(rels)
	# What the ruler has actually said to them, so they can refer back to it
	# rather than meeting the player fresh every time (AgentMemory).
	var memory := AgentMemory.describe_for(state, id)
	if memory != "":
		lines += "\nWhat you remember being said:\n" + memory
	# What they know and believe (KnowledgeBase) — only THEIR facts, at THEIR
	# credibility. The kernel's hidden truth flags never enter any prompt.
	var knowledge := KnowledgeBase.describe_for(data, state, id)
	if knowledge != "":
		lines += "\nWhat you know and believe:\n" + knowledge
	return lines

## "- CODE: notes" for every legal action, then the laws LAW_SET may name
## (the model cannot read data/realm/laws.csv): each law's code, label, values and
## the value decreed now.
static func action_catalog(state: GameState, data: DataRepository) -> String:
	var catalog := ""
	for code: String in data.actions:
		if ActionSystem.executes(data, code):
			catalog += "- %s: %s\n" % [code, data.actions[code].notes]
	catalog += "Kinds for ARMY_TASK: %s\n" % "|".join(PackedStringArray(ActionSystem.task_kinds(data)))
	if data.actions.has(CourierOrder.Decree.ACTION) and not data.laws.is_empty():
		catalog += "Laws for %s (law: label, values, decreed now):\n" % CourierOrder.Decree.ACTION
		for law in data.laws:
			var d := data.laws[law]
			var span := "%d..%d" % [d.lowest, d.highest] if d.is_range() else "|".join(PackedStringArray(d.options))
			catalog += "  %s: %s, %s, now %s\n" % [law, d.label, span,
				LawSystem.decreed(data, state, law)]
	for company in data.companies:
		if Msg.is_ok(Companies.hire_refusal(data, state, company)):
			catalog += "Company for %s: %s, %s\n" % [Companies.HIRE, company, Words.text(data, state, Companies.offers(data)[data.companies.keys().find(company)].label)]
	var sites := ProvinceRoads.sites(data, state)
	if not sites.is_empty():
		catalog += "Provinces for BUILD_ECONOMIC, project road (code: name, price from the ruler's own purse, gold a month it brings):\n"
		for province in sites:
			catalog += "  %s: %s, %d, %d\n" % [province, data.provinces[province].label,
				ProvinceRoads.price_of(data, state, province), ProvinceRoads.gain_of(data, state, province)]
	for seat: String in CouncilSeats.to_fill(data, state):
		catalog += "Candidates for %s, seat %s: %s\n" % [CouncilSeats.RECRUIT, seat, ", ".join(PackedStringArray(
			CouncilSeats.open_rows(data, state, seat).map(func(row: SeatCandidate) -> String: return row.candidate)))]
	return catalog

## The model's language (I18N.md §6): its narrative and reasons
## are model text, kept as written, so they are asked for in the language the
## player reads now (TranslationServer's locale, named in English for the
## model). Codes, paths and tones stay as the catalog gives them.
static func language_line() -> String:
	return "Write the narrative and every reason in %s; keep every code, path, id and tone exactly as given. %s" % [language(), PLAIN_WORDS]


## The language the player reads now, named in English.
static func language() -> String:
	return TranslationServer.get_locale_name(TranslationServer.get_locale())


## Compact kernel-truth snapshot for a typed order's reply ("how is my
## army?" must be answered from these, not hallucinated).
static func realm_facts(state: GameState) -> String:
	var parts: Array = []
	for m in ["treasury", "grain", "unrest", "legitimacy", "army_quality",
			"church_opinion", "peasant_contentment", "tax_income", "tax_rate"]:
		if state.metrics.has(m):
			parts.append("%s %d" % [m, int(state.metrics[m])])
	return ", ".join(parts) + ". Season: %s, year %d." % [state.season(), state.year()]

## The single order call: the kernel-chosen speaker
## answers in character AND translates the words into impacts. Two parts,
## one reply, bound by the correlation rules below; the validator and the
## ledger clamp everything the model proposes, and the model may only move
## the fields WorldLedger.prompt_catalog offers.
static func order_prompts(player_text: String, speaker_id: String, state: GameState,
		data: DataRepository) -> Dictionary:
	var persona := persona_context(speaker_id, state, data) if speaker_id != "" else \
		"the court herald — a neutral clerk who records the ruler's orders and answers plainly."
	var catalog := action_catalog(state, data)
	var ids := ", ".join(state.characters.keys())
	var event_ctx := ""
	if state.pending_event != null:
		var choice_ids := []
		for choice in state.pending_event.choices:
			choice_ids.append("%s (%s)" % [choice.choice_id, _choice_label(data, state.pending_event.event_id, choice.choice_id)])
		event_ctx = ("\nAn event awaits a decision. To resolve it use action_code"
			+ " EVENT_CHOICE with params {\"choice_id\": one of: %s}.") % ", ".join(choice_ids)
	var debate := CouncilDebates.standing(state)
	if debate != null:
		event_ctx += ("\nTwo ministers have fallen out before the ruler over the decision \"%s\" and wait for a ruling: %s"
			+ " approves of it, %s does not. If the ruler's words settle it, use action_code %s with params {\"side\": one of: %s, %s"
			+ " (the one the ruler agrees with), %s (the ruler takes no side)}.") % [Words.text(data, state, debate.label),
			__named(state, debate.favours), __named(state, debate.opposes), CouncilDebates.RULE, debate.favours, debate.opposes,
			CouncilDebates.NEITHER]
	var system := """You roleplay one voice at a medieval royal court, speaking to the ruler. You are %s
The realm today (engine truth — quote these numbers, never invent others):
%s
You answer the ruler's words in character AND translate them into game effects.
Output ONLY a JSON object, no prose outside it, shaped exactly:
{"narrative": "1-3 sentences in your own voice",
 "impacts": {"actions": [{"action_code": "...", "params": {}, "target": ""}],
			 "world": [{"path": "...", "delta": 0, "reason": "a few words"}],
			 "court_reaction": {"addressed": [], "tone": "neutral", "promises": []}}}
Rules that bind the two parts together:
- Every world impact is something the narrative says happens; the narrative claims no change that is not in impacts.
- Prefer a legal action whenever one fits the order; use world impacts only for concrete consequences no action covers.
- Every impact carries a reason of a few words, in your voice.
- If the ruler only asks or converses, leave actions and world empty and let the narrative answer.
Legal action codes (use ONLY these):
%s
Fields you may move, with their caps (a delta beyond the cap is clamped; you may only move your own realm's fields):
%s
Character ids for target/addressed: %s
tone is one of respectful|neutral|curt|flattering|threatening|dismissive.%s
promise_code in promises MUST be one of the legal action codes above.
%s
Current tick: %d.""" % [persona, realm_facts(state), catalog,
		WorldLedger.prompt_catalog(data, state), ids, event_ctx, language_line(), state.tick]
	return {"system": system, "user": player_text}

## A council debate's one call: both ministers' speeches, and nothing else. Who argues, over
## what and what came of it are the kernel's; the model gives them the words.
static func debate_prompts(debate: CouncilDebate, state: GameState, data: DataRepository) -> Dictionary:
	var system := """You write one short exchange at a medieval royal council, before the ruler. Two ministers have fallen out over a decision the ruler has already taken: "%s". What divides them is %s.
FIRST, who approves of the decision: %s
SECOND, who does not, and answers the first: %s
The realm today (engine truth: name no number that is not here):
%s
Output ONLY a JSON object, no prose outside it, shaped exactly:
{"favours": "what the first says", "opposes": "what the second answers"}
- Two to four spoken sentences each, to the ruler, in that person's own voice and temper. No names before the words, no stage directions.
- The second answers what the first has just said.
- They argue. Nobody decides anything, promises anything, or tells of anything that has happened beyond the decision and the facts above.
Write both in %s. %s""" % [Words.text(data, state, debate.label), Words.word("ideology.axis", debate.axis),
		persona_context(debate.favours, state, data), persona_context(debate.opposes, state, data),
		realm_facts(state), language(), PLAIN_WORDS]
	return {"system": system, "user": "Let them speak."}


static func __named(state: GameState, id: String) -> String:
	return "%s (%s)" % [id, (state.characters[id] as Character).display_name]

# No event prompt exists by design. Event stories
# are fixed authored prose from game_story/RANDOM_EVENTS.md, delivered by
# Voicer.voice_event without a model. Do not add one back: if an event needs
# different words, write them in the story document.


## A pending event's choice as the prompt names it: the choice row's English
## label (prompt lines are English; the screens word the pending label).
static func _choice_label(data: DataRepository, event_id: String, choice_id: String) -> String:
	for c in data.event_choices_all():
		if c.event_id == event_id and c.choice_id == choice_id:
			return c.label
	return choice_id

