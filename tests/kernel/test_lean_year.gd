extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The hungry year (docs/design/PROLOGUE_ACTS.md §3.4): the Dearth hazard laid
## by the `hazard:` op over the realm's food land, the yield it takes there and
## the realm's toll a month while it lasts.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


func _good_of(s: GameState, cell: int) -> String:
	return String((repo.manor_focus.get(ManorFocus.focus_of(repo, s, cell), {}) as Dictionary).get("good_code", ""))


## A crown-realm manor whose chief good is `good`, or -1.
func _manor_of(s: GameState, good: String) -> int:
	var provinces: Array = Array(MapOwnership.provinces_of(repo, s, repo.resolve_realm("player_realm")))
	provinces.sort()
	for p: String in provinces:
		for cell: int in MapManors.manors_of_province(repo, p, s):
			if _good_of(s, cell) == good and int(ManorEconomy.focus_units(repo, s, cell,
					MapManors.people_of(repo, s, cell), s.tick)["units"]) > 0:
				return cell
	return -1


## A campaign the lean year has not been laid over.
func __before_it() -> GameState:
	var s := SuiteData.campaign(repo, 44)
	s.hazards.erase("dearth")
	s.hazards_rev += 1
	return s


func test_the_op_lays_the_lean_year_over_the_realms_food_land_for_its_months() -> void:
	var s := __before_it()
	s.tick = 1
	var out := EventEffects.apply("hazard:Dearth", s, repo)
	assert_eq(StateRecord.save_list(out), [{"kind": "hazard", "about": "dearth"}])
	var h: Dictionary = s.hazards["dearth"]
	var k := Hazards.kind_of(repo, "Dearth")
	assert_eq(int(h["start"]), 1)
	assert_eq(int(h["end"]), 1 + int(k["months"]), "it ends with the harvest")
	assert_eq(h["label"], Msg.make("hazard.label.dearth"))
	var realm: Array = Array(MapOwnership.provinces_of(repo, s, repo.resolve_realm("player_realm")))
	assert_gt((h["cells"] as Array).size(), 0)
	for cell: int in h["cells"]:
		assert_has(k["goods"], _good_of(s, cell), "only food land")
		assert_has(realm, MapManors.province_of(repo, cell, s), "only the realm's")
	assert_eq(EventEffects.apply("hazard:Dearth", s, repo), [], "laid once")


func test_the_lean_year_takes_the_yield_of_food_land_and_gives_it_back() -> void:
	var s := __before_it()
	s.tick = 1
	var field := _manor_of(s, "grain")
	var wood := _manor_of(s, "wood")
	assert_ne(field, -1, "the realm grows grain")
	var full := int(ManorEconomy.focus_units(repo, s, field, MapManors.people_of(repo, s, field), s.tick)["units"])
	var timber := int(ManorEconomy.focus_units(repo, s, wood, MapManors.people_of(repo, s, wood), s.tick)["units"])
	var before := int(RealmEconomy.realm(repo, s)["realm"]["civil"])
	EventEffects.apply("hazard:Dearth", s, repo)
	var lean := int(ManorEconomy.focus_units(repo, s, field, MapManors.people_of(repo, s, field), s.tick)["units"])
	var permille := int(Hazards.kind_of(repo, "Dearth")["yield_permille"])
	assert_eq(lean, int(roundf(float(full) * float(permille) / 1000.0)), "the field gives its share")
	if wood != -1:
		assert_eq(int(ManorEconomy.focus_units(repo, s, wood, MapManors.people_of(repo, s, wood), s.tick)["units"]),
			timber, "timber is not food")
	assert_lt(int(RealmEconomy.realm(repo, s)["realm"]["civil"]), before,
		"the realm's month sees it at once, in the same tick")
	assert_eq(Hazards.yield_permille(repo, s, field, "grain"), permille)
	s.tick = int(s.hazards["dearth"]["end"])
	assert_eq(Hazards.yield_permille(repo, s, field, "grain"), 1000, "the harvest ends it")


func test_while_it_lasts_the_realm_pays_its_toll_each_month_with_its_reason() -> void:
	var s := __before_it()
	var engine := TickEngine.new(repo)
	engine.advance(s)
	EventEffects.apply("hazard:Dearth", s, repo)
	var k := Hazards.kind_of(repo, "Dearth")
	var r := engine.advance(s)
	var why := Msg.make("world.month.hazard", {"hazard": Msg.make("hazard.label.dearth")})
	var seen := {}
	for d in r.metric_deltas:
		if d.reason == why:
			seen[d.metric] = d.delta
	assert_eq(seen, {"unrest": float(k["unrest"]), "peasant_contentment": float(k["contentment"])})
	s.tick = int(s.hazards["dearth"]["end"])
	assert_eq(Hazards.realm_toll(repo, s), [], "no toll after the harvest")


## The reign begins under it, whether or not the council is ever heard.
func test_the_reign_begins_under_the_lean_year() -> void:
	var s := CampaignFactory.new_campaign(repo, 44)
	var h: Dictionary = s.hazards["dearth"]
	assert_eq([int(h["start"]), int(h["end"])], [0, int(Hazards.kind_of(repo, "Dearth")["months"])])
	var why := Msg.make("world.month.hazard", {"hazard": Msg.make("hazard.label.dearth")})
	var r := TickEngine.new(repo).advance(s)
	assert_true(r.metric_deltas.any(func(d: Change.OfMetric) -> bool: return d.reason == why),
		"its toll is paid with the first matter unanswered")
	for c in repo.chapter_event_choices:
		assert_false(String(c["effects"]).contains("hazard:Dearth"), "%s/%s" % [c["event_id"], c["choice_id"]])
