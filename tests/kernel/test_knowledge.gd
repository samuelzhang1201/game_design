extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Per-character knowledge: facts carry knower lists, so who knows what is
## the kernel's business, never the model's.

var data: DataRepository
var state: GameState

func before_each() -> void:
	data = SuiteData.repo()
	state = SuiteData.campaign(data, 42)

func test_seed_facts_load_into_state() -> void:
	assert_gte(state.knowledge.size(), 9, "seed facts present")
	assert_true(state.knowledge.has("fact_chancellor_graft"))

func test_every_seed_knower_exists_in_the_roster() -> void:
	# init_from_data silently `continue`s past any id not in the roster, so
	# asserting against state.knowledge (post-filter) can never fail. Assert
	# against data.facts.csv rows directly so a typo in initial_knowers is
	# actually caught.
	for row in data.facts:
		var raw := String(row.get("initial_knowers", ""))
		if raw == KnowledgeBase.ALL_KNOWERS:
			continue
		for id in raw.split("|", false):
			assert_true(state.characters.has(String(id)),
				"%s knower %s is a real character" % [String(row["fact_code"]), id])

func test_secret_is_known_only_to_its_knowers() -> void:
	assert_true(KnowledgeBase.knows(state, "char_steward", "fact_chancellor_graft"))
	assert_true(KnowledgeBase.knows(state, "char_spymaster", "fact_chancellor_graft"))
	assert_false(KnowledgeBase.knows(state, "char_marshal", "fact_chancellor_graft"),
		"the Marshal has not heard about the graft")
	assert_false(KnowledgeBase.knows(state, "you", "fact_chancellor_graft"),
		"nor has the king — this is the plot")

func test_common_sense_is_known_by_everyone_at_full_credibility() -> void:
	for id in state.characters:
		assert_true(KnowledgeBase.knows(state, String(id), "common_dragons"),
			String(id) + " has common sense")
		assert_eq(KnowledgeBase.credibility_of(state, String(id), "common_dragons"), 100.0)

func test_learn_adds_a_knower_at_the_given_credibility() -> void:
	KnowledgeBase.learn(state, "char_marshal", "fact_chancellor_graft", 42.0)
	assert_true(KnowledgeBase.knows(state, "char_marshal", "fact_chancellor_graft"))
	assert_eq(KnowledgeBase.credibility_of(state, "char_marshal", "fact_chancellor_graft"), 42.0)
	# Learning again moves how firmly they hold it.
	KnowledgeBase.learn(state, "char_marshal", "fact_chancellor_graft", 50.0)
	assert_eq(KnowledgeBase.credibility_of(state, "char_marshal", "fact_chancellor_graft"), 50.0)

func test_credibility_of_unknown_fact_is_zero() -> void:
	assert_eq(KnowledgeBase.credibility_of(state, "char_marshal", "fact_chancellor_graft"), 0.0)

func test_add_fact_creates_a_runtime_fact() -> void:
	KnowledgeBase.add_fact(state, "fact_test_lie", KnownFact.new(KnownFact.SECRET,
		Statement.new("loyalty", "you", "The king lied about the granaries.")))
	KnowledgeBase.learn(state, "char_chaplain", "fact_test_lie", 90.0)
	assert_true(KnowledgeBase.knows(state, "char_chaplain", "fact_test_lie"))
	assert_eq(state.knowledge["fact_test_lie"].said.text,
		"The king lied about the granaries.")

func test_facts_about_filters_by_type_and_subject_for_one_knower() -> void:
	# Not a literal kingdom: the muster fact names the raider_realm slot, so
	# this follows whatever kingdom the loaded map binds it to.
	var raider := data.resolve_realm("raider_realm")
	var asked := Statement.new("army_size", raider)
	assert_eq(KnowledgeBase.facts_about(state, "char_spymaster", asked).keys(), ["fact_raider_muster"])
	assert_eq(KnowledgeBase.facts_about(state, "char_chaplain", asked).size(), 0,
		"the chaplain knows nothing of the raiders' muster")

## What a character knows must reach their voice.
## describe_for phrases each fact at the character's OWN credibility and
## never exposes the kernel's hidden truth flag.
func test_describe_for_speaks_confidence_never_truth() -> void:
	var text := KnowledgeBase.describe_for(data, state, "char_steward")
	assert_string_contains(text, "skimmed the treasury",
		"a knower's sheet carries the secret")
	assert_string_contains(text, "a secret — do not reveal it lightly")
	assert_false("true" in text.to_lower().replace("treasury", ""),
		"the hidden truth flag never appears")
	assert_false("skimmed" in KnowledgeBase.describe_for(data, state, "char_marshal"),
		"a non-knower's sheet never carries it")

func test_describe_for_confidence_bands_follow_balance_thresholds() -> void:
	KnowledgeBase.learn(state, "char_marshal", "fact_chancellor_graft", 80.0)
	assert_string_contains(KnowledgeBase.describe_for(data, state, "char_marshal"),
		"You know: The Chancellor has skimmed")
	KnowledgeBase.learn(state, "char_marshal", "fact_chancellor_graft", 60.0)
	assert_string_contains(KnowledgeBase.describe_for(data, state, "char_marshal"),
		"You believe: The Chancellor has skimmed")
	KnowledgeBase.learn(state, "char_marshal", "fact_chancellor_graft", 30.0)
	assert_string_contains(KnowledgeBase.describe_for(data, state, "char_marshal"),
		"You have heard, though you doubt it: The Chancellor has skimmed")

func test_describe_for_marks_a_believed_claim_as_hearsay() -> void:
	# The shape ClaimLedger.record mints for a believed claim: a rumor-kind
	# fact taught to the listener. A swallowed lie must read as hearsay, at
	# the listener's credibility — never as firsthand knowledge.
	KnowledgeBase.add_fact(state, "claim_test", KnownFact.new(KnownFact.RUMOUR,
		Statement.new("grain", "eastmarch", "The granaries of Eastmarch are full.", false), "char_chancellor"))
	KnowledgeBase.learn(state, "char_marshal", "claim_test", 60.0)
	var text := KnowledgeBase.describe_for(data, state, "char_marshal")
	assert_string_contains(text, "You believe: The granaries of Eastmarch are full.")
	assert_string_contains(text, "(hearsay)",
		"a swallowed claim reads as hearsay, not firsthand knowledge")

func test_knowledge_survives_save_round_trip() -> void:
	KnowledgeBase.learn(state, "char_marshal", "fact_chancellor_graft", 42.0)
	var restored := GameState.from_dict(state.to_dict())
	assert_true(KnowledgeBase.knows(restored, "char_marshal", "fact_chancellor_graft"))
	assert_eq(KnowledgeBase.credibility_of(restored, "char_marshal", "fact_chancellor_graft"), 42.0)
	assert_eq(restored.knowledge["fact_chancellor_graft"].said.truth, true)

func test_pre_feature_save_loads_with_empty_knowledge() -> void:
	var d := state.to_dict()
	d.erase("knowledge")
	var restored := GameState.from_dict(d)
	assert_not_null(restored, "old saves are not refused")
	assert_eq(restored.knowledge.size(), 0)

## A save from before a row of data/intel/facts.csv is given that fact as a new
## reign holds it, whichever row it is.
func test_a_save_without_a_fact_is_given_it() -> void:
	for row: Dictionary in data.facts:
		var code := String(row["fact_code"])
		var old := GameState.from_dict(state.to_dict())
		old.knowledge.erase(code)
		KnowledgeBase.ensure(data, old)
		assert_eq(StateRecord.save_table(old.knowledge), StateRecord.save_table(state.knowledge), code)

## What the reign has learned, been caught out in or made up since stays as it is.
func test_the_facts_a_save_holds_are_left_alone() -> void:
	KnowledgeBase.learn(state, "you", "fact_raider_muster", 85.0)
	KnowledgeBase.unlearn(state, "char_marshal", "fact_raider_muster")
	KnowledgeBase.add_fact(state, "claim_test", KnownFact.new(KnownFact.SECRET,
		Statement.new("", "", "The granaries are full.", false)))
	var before := StateRecord.save_table(state.knowledge)
	KnowledgeBase.ensure(data, state)
	assert_eq(StateRecord.save_table(state.knowledge), before)

## An older save lists who knows a fact beside how firmly each holds it. One it lists without a
## firmness still knows it, and one it does not list does not.
func test_an_older_save_keeps_who_knows_what() -> void:
	var saved := state.to_dict()
	var row: Dictionary = saved.knowledge["fact_chancellor_graft"]
	row["knowers"] = ["char_steward", "char_marshal"]
	row["credibility"] = {"char_steward": 80.0, "char_spymaster": 90.0}
	var restored := GameState.from_dict(saved)
	assert_eq(restored.knowledge["fact_chancellor_graft"].credibility, {"char_steward": 80.0, "char_marshal": 0.0})
	assert_does_not_have(restored.to_dict().knowledge["fact_chancellor_graft"], "knowers")
