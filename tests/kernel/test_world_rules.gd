extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The deterministic floor that overrides any model verdict.

var data: DataRepository

func before_each() -> void:
	data = SuiteData.repo()


## Each kind of impossible claim is vetoed by its own rule, with a reason.
func _broken(claim_type: String, text: String, magnitude := 0.0) -> String:
	return WorldRules.broken_by(data, Statement.new(claim_type, "", text, true, magnitude))

func test_impossible_claims_are_vetoed_by_their_rule() -> void:
	for case in [
			["identity", "I am a dragon", "onto_dragon"],
			["event_report", "He came back from the dead", "onto_resurrection"],
			["identity", "She is immortal", "onto_magic"],
			["event_report", "They fired a cannon", "era_gunpowder"],
			["event_report", "He watched through a telescope", "era_optics"]]:
		assert_eq(_broken(case[0], case[1]), case[2], case[1])
		assert_ne(String(data.world_rules[case[2]].get("notes", "")), "", "%s says why" % case[2])

func test_ontology_match_is_case_insensitive() -> void:
	assert_eq(_broken("identity", "I AM A DRAGON"), "onto_dragon")

func test_magnitude_beyond_bound_is_vetoed() -> void:
	assert_eq(_broken("army_size", "I command a great host", 100000000.0), "mag_army")

func test_magnitude_within_bound_passes() -> void:
	assert_eq(_broken("army_size", "I command eight thousand", 8000.0), "")

func test_plausible_claim_is_not_vetoed() -> void:
	assert_eq(_broken("event_report", "The granary is full"), "")

func test_magnitude_rule_ignores_other_claim_types() -> void:
	# A huge number in a claim type with no magnitude rule must pass.
	assert_eq(_broken("intent", "I mean to build much", 100000000.0), "")
