extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Foraging and desertion, data layer.

const KEYS: Array[String] = [
	"forage_start_days", "forage_start_morale", "forage_start_training",
	"forage_start_days_obey", "forage_start_morale_obey", "forage_start_training_obey",
	"forage_stop_days", "forage_stop_morale", "forage_supply_per_food_unit",
	"forage_spring_permille", "forage_summer_permille", "forage_autumn_permille", "forage_winter_permille",
	"forage_share_permille", "forage_strip_k", "forage_recover_permille", "forage_bare_permille",
	"forage_word_rich_permille", "forage_word_fair_permille",
	"forage_hazard_strip_permille", "forage_hazard_strip_permille_protected",
	"forage_morale_month", "forage_training_month", "forage_training_floor", "forage_harass_permille",
	"forage_protect_cut_permille", "forage_incident_legitimacy",
	"forage_grievance_month", "forage_grievance_month_protected",
	"desert_morale", "desert_training", "desert_supply_days", "desert_permille_per_day",
	"desert_mult_fine", "desert_mult_lenient", "desert_mult_hanging",
	"desert_news_cumulative_permille",
]

## Each conduct message and the params its words fill (locale conduct.<key>).
const WORDS: Dictionary = {
	"forage_unlawful": ["regiment", "province"], "forage_incident": ["regiment", "province", "kingdom"],
	"forage_havoc": ["province"], "stripped_bare": ["province"], "deserting": ["regiment"],
	"deserting_big": ["regiment"], "crown_answers": ["regiment", "legitimacy"],
}

var repo: DataRepository

func before_each() -> void:
	repo = SuiteData.repo()

func _rows(law: String, value: String) -> Array[LawEffect]:
	var out: Array[LawEffect] = []
	for r in repo.law_effects:
		if r.law_code == law and r.value == value:
			out.append(r)
	return out

func test_balance_keys_exist() -> void:
	for k in KEYS:
		assert_true(repo.balance.has(k), "army/balance.csv has " + k)
	assert_eq(repo.bal("forage_start_days"), 3.0)
	assert_eq(repo.bal("desert_mult_hanging"), 400.0)
	assert_eq(repo.bal("forage_winter_permille"), 300.0)

func test_desertion_penalty_is_in_the_military_law_catalog() -> void:
	assert_eq(LawSystem.codes_on(repo, "military").size(), 23)
	var d := LawSystem.def(repo, "desertion_penalty")
	assert_eq(d.options, ["fine", "lenient", "hanging"])
	assert_eq(d.default_value, "fine")
	assert_eq(d.kind, LawRule.CHOICE)
	assert_eq(d.group, "discipline")
	assert_true(d.for_camps)

func test_effect_rows() -> void:
	assert_eq(_rows("desertion_penalty", "fine").size(), 0)
	var len_rows := _rows("desertion_penalty", "lenient")
	assert_eq(len_rows.size(), 1)
	assert_eq(len_rows[0].channel, "morale_mark")
	assert_eq(len_rows[0].worth(repo), 1.0)
	var hang := _rows("desertion_penalty", "hanging")
	assert_eq(hang.size(), 3)
	var by: Dictionary[String, LawEffect] = {}
	for r in hang:
		by[r.channel] = r
	assert_eq(by["peasant_contentment"].worth(repo), -0.3)
	assert_eq(by["legitimacy"].worth(repo), -0.2)
	assert_eq(by["morale_mark"].worth(repo), -1.0)
	for r in len_rows + hang:
		assert_false(r.once)
		assert_false(Msg.is_blank(r.reason), "every effect has a reason")
		var want := "unit" if r.channel == "morale_mark" else "army"
		assert_eq(r.share, want)

func test_every_conduct_word_has_its_placeholders() -> void:
	for k: String in WORDS:
		var key := "conduct." + k
		var text := String(TranslationServer.translate(key))
		assert_ne(text, key, "the table words " + key)
		for p: String in WORDS[k]:
			assert_string_contains(text, "{%s}" % p, key)
		assert_eq(text.count("{"), (WORDS[k] as Array).size(), key + " fills no other param")
