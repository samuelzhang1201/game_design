extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The law tables, state and reads.

var repo: DataRepository
var s: GameState
var realm: String

func before_each() -> void:
	repo = SuiteData.repo()
	s = SuiteData.campaign(repo, 42)
	realm = repo.resolve_realm("player_realm")

func test_the_tables_load_all_laws_in_three_pages() -> void:
	assert_eq(repo.laws.size(), 31)
	assert_eq(LawSystem.codes_on(repo, "military").size(), 23)
	assert_eq(LawSystem.codes_on(repo, "economy").size(), 5)
	assert_eq(LawSystem.codes_on(repo, "politics").size(), 3)
	assert_eq(LawSystem.codes_on(repo, "economy"), ["tax_rate", "tariff_rate", "grain_ration", "patronage", "guild_charter"], "file order")
	assert_ne(Words.word("law", "page_military"), "law.page_military")

## A military law's `group` is a key whose title is locale law.group_<key>
## (the laws screen prints it); the other pages' laws have none. A group's
## laws stand together in file order, so each title is printed once.
func test_each_military_group_is_a_key_titled_in_the_words() -> void:
	var seen: Array = []
	var last := ""
	for law in repo.laws:
		var group := repo.laws[law].group
		if repo.laws[law].tab != "military":
			assert_eq(group, "", law + " is on a page without groups")
			continue
		assert_ne(Words.word("law", "group_" + group), "law.group_" + group, "%s's group %s has a title" % [law, group])
		if group != last:
			assert_false(group in seen, group + " stands together")
			seen.append(group)
			last = group
	assert_eq(seen, ["conduct", "discipline", "chivalry", "arms"])

## Every law_effects.csv row names a known law and one of its values —
## blank only for a range law's once-row, which is paid per point of change —
## and an amount that is a number or a balance key.
func test_every_effect_row_names_a_law_and_an_allowed_value() -> void:
	assert_gt(repo.law_effects.size(), 0)
	for row in repo.law_effects:
		var law := row.law_code
		var d := LawSystem.def(repo, law)
		assert_not_null(d, "%s is a law" % law)
		if d == null:
			continue
		var v := row.value
		if d.is_range() and row.once:
			assert_eq(v, "", "%s: a range's once-row is per point" % law)
		else:
			assert_true(LawSystem.allowed(repo, law, v), "%s: %s is a value of it" % [law, v])
		assert_ne(row.reason.strip_edges(), "", "%s: every row carries a reason" % law)
		var amount := row.amount
		if row.channel == "flag":
			# a flag changes nothing: it has no amount
			assert_eq(amount, "", "%s: a flag carries no amount" % law)
			continue
		assert_true(amount.is_valid_float() or repo.balance.has(amount.trim_prefix("-")),
			"%s: %s is a number or a balance key" % [law, amount])
		if row.once:
			assert_eq(row.share, LawEffect.PEOPLE, "%s: a one-shot is shared by people" % law)
			assert_true(s.metrics.has(row.channel), "%s: %s is a metric" % [law, row.channel])

## Every law's default, pinned (the default first: a law is a tool the crown imposes, so every
## toggle starts off) and the starting values of the tax, tariff, grain, justice and church laws — a slip in
## laws.csv fails here by name.
func test_every_default_is_the_specs() -> void:
	var want := {
		"tax_rate": "5", "tariff_rate": "3", "grain_ration": "market",
		"justice_severity": "3", "church_policy": "none",
		"plunder": "forbid", "obey_command": "off", "protect_church": "off",
		"protect_women": "off", "no_havoc": "off", "register_prisoners": "off",
		"wear_badges": "off", "no_feuds": "off", "desertion_penalty": "fine", "quarter": "give", "ransom": "ransom",
		"truce_days": "off", "envoys": "off", "ransom_captor_share": "300",
		"knightly_orders": "off", "tournaments": "off", "heavy_levy": "off", "arsenal_decree": "none",
		"patronage": "none", "guild_charter": "none", "tolerance": "none",
		"prisoner_treatment": "protect", "wounded_evacuation": "protect", "safe_withdrawal": "deny",
		"battle_tactics": "unrestricted", "own_surrender": "allow"}
	assert_eq(repo.laws.size(), want.size(), "every declared law")
	for law in repo.laws:
		assert_true(want.has(law), "%s is a law of the spec" % law)
		assert_eq(repo.laws[law].default_value, String(want.get(law, "")), law)
		if repo.laws[law].kind == LawRule.TOGGLE:
			assert_eq(repo.laws[law].options, ["off", "on"], "%s: off first" % law)

func test_a_fresh_campaign_follows_the_defaults_and_the_metrics() -> void:
	assert_eq(LawSystem.decreed(repo, s, "tax_rate"), str(int(s.metrics["tax_rate"])))
	assert_eq(LawSystem.decreed(repo, s, "tariff_rate"), str(int(s.metrics["tariff_rate"])))
	assert_eq(LawSystem.decreed(repo, s, "grain_ration"), "market")
	var held := MapOwnership.provinces_of(repo, s, realm)
	assert_false(held.is_empty())
	for code: String in held:
		assert_eq(LawSystem.value(repo, s, "tax_rate", code), str(int(s.metrics["tax_rate"])), code)
		assert_eq(LawSystem.number(repo, s, "tariff_rate", code), int(s.metrics["tariff_rate"]), code)
		assert_eq(LawSystem.value(repo, s, "justice_severity", code), "3", code)
		assert_eq(LawSystem.value(repo, s, "church_policy", code), "none", code)
	var unit := String(s.regiments.keys()[0]) if not s.regiments.is_empty() else "no_such_unit"
	assert_eq(CampLaws.value(repo, s, "plunder", unit), "forbid", "a military law reads its default")
	assert_eq(CampLaws.value(repo, s, "obey_command", unit), "off", "a toggle defaults to off")
	assert_eq(LawSystem.as_number(repo, "obey_command", CampLaws.value(repo, s, "obey_command", unit)), 0)
	for law in repo.laws:
		assert_true(s.law_decree.has(law), law)
		assert_eq(s.law_decree[law].decree_id, 0)

func test_value_falls_back_to_metrics_without_law_state() -> void:
	s.law_decree.clear()
	s.law_in_force.clear()
	s.metrics["tax_rate"] = 7.0
	s.metrics["grain_ration"] = 1.0
	var code: String = MapOwnership.provinces_of(repo, s, realm)[0]
	assert_eq(LawSystem.value(repo, s, "tax_rate", code), "7")
	assert_eq(LawSystem.decreed(repo, s, "tax_rate"), "7")
	assert_eq(LawSystem.value(repo, s, "grain_ration", code), "ration")
	assert_eq(LawSystem.value(repo, s, "justice_severity", code), "3", "no metric: the default")

func test_a_province_without_an_entry_reads_the_default() -> void:
	assert_eq(LawSystem.value(repo, s, "tax_rate", "no_such_province"), "5")

func test_the_law_state_round_trips_the_save() -> void:
	var code: String = MapOwnership.provinces_of(repo, s, realm)[0]
	s.law_decree["tax_rate"] = LawDecree.new("8", 3, 12)
	LawsHeld.follow(s, LawsHeld.PROVINCE_PREFIX + code, "tax_rate", LawVersion.new("8", 3))
	s.law_in_force[LawsHeld.UNIT_PREFIX + "u1"] = LawsHeld.new({"plunder": LawVersion.new("allow", 2)})
	s.law_cooldown["tax_rate"] = 9
	var before := SaveLoad.state_hash(s)
	var d: Dictionary = JSON.parse_string(JSON.stringify(s.to_dict()))
	var back := GameState.from_dict(d)
	assert_eq(SaveLoad.state_hash(back), before)
	assert_eq(back.law_decree["tax_rate"].decree_id, 3)
	assert_eq(typeof(back.law_decree["tax_rate"].decree_id), TYPE_INT)
	assert_eq(back.law_cooldown["tax_rate"], 9)
	assert_eq(LawSystem.value(repo, back, "tax_rate", code), "8")

func test_an_older_save_is_seeded_from_the_metrics() -> void:
	var d := s.to_dict()
	d.erase("law_decree")
	d.erase("law_in_force")
	d.erase("law_cooldown")
	var back := GameState.from_dict(d)
	assert_true(back.law_decree.is_empty())
	LawSystem.ensure(repo, back)
	assert_eq(LawSystem.decreed(repo, back, "tax_rate"), str(int(back.metrics["tax_rate"])))
	var code: String = MapOwnership.provinces_of(repo, back, realm)[0]
	assert_eq(LawSystem.value(repo, back, "tax_rate", code), str(int(back.metrics["tax_rate"])))
	# ensure leaves a state that already has laws alone
	back.law_decree["tax_rate"].value = "9"
	LawSystem.ensure(repo, back)
	assert_eq(LawSystem.decreed(repo, back, "tax_rate"), "9")

func test_weighted_number_is_the_people_weighted_mean() -> void:
	var held := MapOwnership.provinces_of(repo, s, realm)
	var weighted := 0
	var people := 0
	for i in range(held.size()):
		var code: String = held[i]
		var v := 2 if i == 0 else 8
		LawsHeld.follow(s, LawsHeld.PROVINCE_PREFIX + code, "tax_rate", LawVersion.new(str(v)))
		var here := int(roundf(float(WorldFigures.value_of(repo, s, "economy.provinces.%s.rural_population" % code)))) \
			+ int(roundf(float(WorldFigures.value_of(repo, s, "economy.provinces.%s.urban_population" % code))))
		weighted += here * v
		people += here
	assert_gt(people, 0)
	assert_almost_eq(RealmEconomy.weighted_number(repo, s, "tax_rate"), float(weighted) / float(people), 0.00001)
	if held.size() > 1:
		var mean := RealmEconomy.weighted_number(repo, s, "tax_rate")
		assert_true(mean > 2.0 and mean < 8.0, "between the two values: %s" % mean)
	# one place alone: its own value
	if held.size() == 1:
		assert_eq(RealmEconomy.weighted_number(repo, s, "tax_rate"), 2.0)
