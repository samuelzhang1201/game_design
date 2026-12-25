extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")

## Losing any of these fields would release reserved people or replay a paid event.
func test_personnel_and_pending_recruitment_survive_json() -> void:
	var raw := SuiteData.campaign(SuiteData.repo(), 42).to_dict()
	var fields := {
		"military_rosters": {"unit": {"commander_id": "noble", "cohort_ids": ["cohort"]}},
		"military_cohorts": {"cohort": {"id": "cohort", "unit_code": "unit", "source_province": "p",
			"source_population_field": "rural_population", "identity": "commoner", "family_name": "",
			"initial": 210, "fit": 80, "wounded": 20, "captured_current": 60, "dead": 40, "released": 10, "stage": "active"}},
		"military_events": {"battle:1:loss": {"request_digest": "d", "reason": "a loss",
			"moves": [{"cohort_id": "cohort", "from": "fit", "to": "dead", "count": 40}]}},
		"recruitment_projects": {"project": __levy().to_dict()},
		"military_migration": {"version": 1, "status": "main_v7_imported", "organization_version": 0,
			"organization_pending": true, "unit_mapping": {"unit": ["unit", "unit_2"]}, "a_later_key": {"n": 1}},
	}
	for key: String in fields:
		raw[key] = fields[key]
	var loaded := GameState.from_dict(JSON.parse_string(JSON.stringify(raw)))
	assert_not_null(loaded)
	for key: String in fields:
		var held: Variant = loaded.get(key)
		assert_eq(held.to_dict() if held is StateRecord else StateRecord.save_table(held), fields[key], key)
		assert_eq(loaded.to_dict().get(key), fields[key], key + " serializes")

func test_old_save_starts_with_empty_personnel_facts() -> void:
	var raw := SuiteData.campaign(SuiteData.repo(), 42).to_dict()
	for key: String in ["military_rosters", "military_cohorts", "military_events", "recruitment_projects", "military_migration"]:
		raw.erase(key)
	var loaded := GameState.from_dict(raw)
	for key: String in ["military_rosters", "military_cohorts", "military_events", "recruitment_projects"]:
		assert_eq(loaded.get(key), {}, key + " awaits repository-aware migration")
	assert_null(loaded.military_migration)


## A levy with something in every field: paid for, split in two while it waited, and over.
func __levy() -> RecruitmentProject:
	var request := RecruitmentProject.Request.of({"request_id": "project", "mode": "new", "arm": "infantry", "unit_code": "",
		"source_province": "p", "source_population_field": "rural_population", "assembly_town": "t", "commander_id": "noble",
		"total": 600, "noble_permille": 50})
	var quote := RecruitmentProject.Quote.new()
	quote.gold = 1440
	quote.unit_code = "recruited:project"
	quote.arm = "infantry"
	quote.equipment = 600
	quote.needs_commander = true
	quote.composition = RecruitmentProject.People.of(570, 29, 1)
	quote.final_composition = RecruitmentProject.People.of(570, 29, 1)
	quote.build_days = 3
	var levy := RecruitmentProject.of(request, quote, ["gathering", "waiting"], 12, Change.OfMetric.new("treasury", -1440, Msg.make("test.paid"), true))
	levy.split(["recruited:project", "second"], ["gathering", "waiting"], {"recruited:project": 300, "second": 300})
	levy.file_receipt(OrderOutcome.new("ARMY_RECRUIT"))
	levy.complete(15, {"recruited:project": RecruitmentProject.People.of(285, 14, 1)})
	return levy
