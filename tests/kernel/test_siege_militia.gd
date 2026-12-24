extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## Town militia: a besieged town with no defenders raises a militia from its
## population (town_militia.csv by works, capped, bounded by what its
## province can still mobilise), enlisted and released through the personnel
## model, so the people are conserved over raise -> dead -> stand down;
## militia never march.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()
	Weather.forget()


## --- helpers ----------------------------------------------------------------

func _urban(s: GameState, prov: String) -> int:
	return int(WorldLedger.value_of(repo, s, MilitaryPopulation.path(prov, "urban_population")))


func _set_urban(s: GameState, prov: String, people: int) -> void:
	WorldLedger.apply(repo, s, MilitaryPopulation.path(prov, "urban_population"), people - _urban(s, prov),
		"test: the province's townsfolk", "test")


func _prov(town: String) -> String:
	return String(repo.burgs[town]["province_code"])


## A town held by `realm`, not the capital, with no unit on its seat and no
## unit of the realm's standing at it.
func _empty_town(s: GameState, realm: String) -> String:
	var towns: Array = repo.burgs.keys()
	towns.sort()
	for t: String in towns:
		if SiegeSystem.holder_of(repo, s, t) != realm or ArmyGround.seat_of(repo, s, t) != "" \
				or String(repo.burgs[t].get("is_capital", "0")) == "1":
			continue
		if SiegeSystem.defenders_of(repo, s, t).is_empty():
			return t
	return ""


## --- the size ---------------------------------------------------------------

func test_size_by_works_and_population() -> void:
	var town := String(repo.burgs.keys()[0])
	var b: Dictionary = repo.burgs[town]
	b["population"] = "12551"
	b["features"] = "walls"
	assert_eq(TownMilitia.size(repo, null, town), {"infantry": 251, "archers": 125},
		"walls: 12551 x 20/1000, x 10/1000")
	b["features"] = "walls|citadel"
	assert_eq(TownMilitia.size(repo, null, town), {"infantry": 376, "archers": 188},
		"a citadel: x 30/1000, x 15/1000")
	b["features"] = "temple"
	assert_eq(TownMilitia.size(repo, null, town), {"infantry": 125, "archers": 62},
		"an open town: x 10/1000, x 5/1000")
	b["features"] = "walls"
	b["population"] = "40000"
	assert_eq(TownMilitia.size(repo, null, town), {"infantry": 400, "archers": 200}, "the caps")


func test_size_bounded_by_what_the_province_can_mobilise() -> void:
	var s := SuiteData.campaign(repo, 7)
	var town := _empty_town(s, repo.resolve_realm("raider_realm"))
	assert_ne(town, "", "an empty raider town")
	var prov := _prov(town)
	repo.burgs[town]["population"] = "40000"
	repo.burgs[town]["features"] = "walls"
	var held := MilitaryPopulation.occupied(s, prov, "urban_population") \
		+ MilitaryPopulation.restricted(s, prov, "urban_population")
	# available = people x 250/1000 - held = 100
	_set_urban(s, prov, (100 + held) * 4)
	assert_eq(MilitaryPopulation.available(repo, s, prov, "urban_population"), 100)
	assert_eq(TownMilitia.size(repo, s, town), {"infantry": 100}, "infantry first takes what is left")


## --- raised at the siege's open ---------------------------------------------

## A crown unit opens a siege of an empty raider town: {s, town, id, code (the
## militia), want (its size before), urban (the ledger before), held (the
## province's occupied before), unit}.
func _foreign() -> Dictionary:
	var s := SuiteData.campaign(repo, 7)
	repo = SuiteData.no_clearance(repo)
	var town := _empty_town(s, repo.resolve_realm("raider_realm"))
	assert_ne(town, "", "an empty raider town")
	var unit := String(Play.land_regiments(repo)[0])
	Play.place(repo, s, unit, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	var prov := _prov(town)
	var want := TownMilitia.size(repo, s, town)
	var urban := _urban(s, prov)
	var held := MilitaryPopulation.occupied(s, prov, TownMilitia.FIELD)
	var id := SiegeRecord.open_units(repo, s, town, repo.resolve_realm("player_realm"), [unit], "task_test")
	var militia: Array = s.sieges[id]["militia"]
	return {"s": s, "town": town, "id": id, "code": "" if militia.is_empty() else String(militia[0]),
		"want": want, "urban": urban, "held": held, "unit": unit, "prov": prov}


## The main host sits down before an empty crown town: {s, town, main, rec}.
func _crown_town() -> Dictionary:
	var s := SuiteData.campaign(repo, 7)
	repo = SuiteData.no_clearance(repo)
	var town := _empty_town(s, repo.resolve_realm("player_realm"))
	assert_ne(town, "", "an empty crown town")
	var main := Play.host(repo, "main")
	for c: String in EnemyAi.regiments_of(s, main):
		Play.place(repo, s, c, Play.town_m(repo, town), ArmySystem.ORDER_GARRISON)
	var mind: Dictionary = s.ai_hosts[main]
	mind["mode"] = "SIEGE"
	mind["target_kind"] = "town"
	mind["target_id"] = town
	EnemyHostMarch.ensure_deployments(repo, s)
	# the hand-set mind reads as an old save's (its `assault` key): forget that
	# conversion, so the siege opens as a fresh one does
	s.sieges.clear()
	mind.erase("siege_id")
	return {"s": s, "town": town, "main": main, "rec": SiegeRecord.ensure_for(repo, s, main)}


func _total(size: Dictionary) -> int:
	var n := 0
	for arm: String in size:
		n += int(size[arm])
	return n


func test_empty_foreign_town_raises_militia() -> void:
	var f := _foreign()
	var s: GameState = f.s
	var code: String = f.code
	var town: String = f.town
	assert_eq(code, "militia:" + String(f.id), "one unit, named by its siege")
	assert_true(s.foes.has(code) and not s.regiments.has(code), "a foe")
	assert_eq(String(s.foes[code]["host"]), "", "in no host")
	assert_eq(TownMilitia.town_of(s, code), town)
	assert_eq(ArmySystem.realm_of(repo, code, s), repo.resolve_realm("raider_realm"), "the defender's")
	assert_eq(ArmyGround.seat_of(repo, s, town), code, "on the seat")
	assert_eq(ArmyGround.seated_in(repo, s, code), town, "it fights from the works")
	assert_eq(SiegeSystem.defenders_of(repo, s, town), [code], "the town's defender")
	var row: Dictionary = s.army_roster[code]
	for arm: String in f.want:
		assert_eq(int(row[arm]), int(f.want[arm]), "%s by the table" % arm)
	assert_eq(String(row["figure"]), TownMilitia.FIGURE, "drawn with the militia's own figure")
	assert_eq(MapRegiments.army_piece(repo, row), String(row["organization_arm"]), "its piece stays its first arm's")
	assert_eq(ArmySystem.fit_count(repo, s, code), _total(f.want), "every man fit")
	assert_eq(_urban(s, f.prov), int(f.urban), "no population debit for the levy")
	assert_eq(MilitaryPopulation.occupied(s, f.prov, TownMilitia.FIELD), int(f.held) + _total(f.want),
		"the men reserved at the town's province")
	assert_eq(MilitaryBootstrap.integrity_error(repo, s), "", "the personnel model holds")


func test_crown_town_militia_is_its_garrison() -> void:
	var f := _crown_town()
	var s: GameState = f.s
	var militia: Array = (f.rec as Dictionary)["militia"]
	assert_eq(militia.size(), 1, "a militia")
	var code := String(militia[0])
	assert_true(s.regiments.has(code), "the crown's own unit")
	assert_eq(ArmySystem.realm_of(repo, code, s), repo.resolve_realm("player_realm"))
	assert_eq(EnemyAi.garrison_of(repo, s, f.town), [code], "the town's garrison")
	assert_gt(SiegeSystem.defend_power(repo, s, f.town), 0, "it defends")
	assert_eq(s.regiments[code].get("house"), MapManors.crown(s), "the king's, as the design says")
	var before: Dictionary = s.regiments[code].duplicate(true)
	HouseLevies.ensure(repo, s)
	assert_eq(s.regiments[code], before, "a load has nothing to add to it")


func test_a_garrison_raises_none() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo = SuiteData.no_clearance(repo)
	var town := ""
	for c: String in Play.land_regiments(repo):
		town = ArmyGround.seated_in(repo, s, c)
		if town != "":
			break
	assert_ne(town, "", "a garrisoned crown town")
	var main := Play.host(repo, "main")
	var mind: Dictionary = s.ai_hosts[main]
	mind["mode"] = "SIEGE"
	mind["target_kind"] = "town"
	mind["target_id"] = town
	var rec := SiegeRecord.ensure_for(repo, s, main)
	assert_eq(rec["militia"], [], "a garrison raises no militia")
	assert_false(s.army_roster.keys().any(func(c: String) -> bool: return c.begins_with("militia:")))


func test_running_siege_from_an_old_save_raises_none() -> void:
	var s := SuiteData.campaign(repo, 7)
	var town := _empty_town(s, repo.resolve_realm("player_realm"))
	var main := Play.host(repo, "main")
	var mind: Dictionary = s.ai_hosts[main]
	mind["mode"] = "SIEGE"
	mind["target_kind"] = "town"
	mind["target_id"] = town
	mind["siege_progress"] = 300
	mind["siege_days"] = 4
	SiegeRecord.migrate(repo, s)
	var rec := SiegeRecord.of_host(s, main)
	assert_eq(int(rec["days"]), 4, "the old siege carries on")
	assert_eq(rec.get("militia", []), [], "no militia for a siege already running")


## --- the people, conserved ----------------------------------------------------

func test_people_conserved_raise_dead_stand_down() -> void:
	var f := _foreign()
	var s: GameState = f.s
	var code: String = f.code
	var total := _total(f.want)
	var died := MilitaryRoster.transfer_units(repo, s, "test:deaths",
		[{"unit_code": code, "from": "fit", "to": "dead", "count": 10}], "test: ten fall on the walls")
	assert_false(died.has("error"), str(died))
	assert_eq(_urban(s, f.prov), int(f.urban) - 10, "a death is the only debit")
	s.sieges.erase(f.id)
	var events := TownMilitia.stand_down(repo, s)
	assert_eq(events.size(), 1)
	assert_eq(String(events[0]["kind"]), "militia_stood_down")
	assert_eq(int(events[0]["released"]), total - 10, "the living released")
	assert_false(s.foes.has(code) or s.army_roster.has(code) or s.military_rosters.has(code), "the unit is gone")
	assert_false(s.military_cohorts.has(code + ":commoner"), "and its people's record")
	assert_eq(ArmyGround.seat_of(repo, s, f.town), "", "the seat empty again")
	assert_eq(_urban(s, f.prov), int(f.urban) - 10, "release adds no one")
	assert_eq(MilitaryPopulation.occupied(s, f.prov, TownMilitia.FIELD), int(f.held), "nobody still reserved")
	assert_eq(s.military_events[code + ":stood_down"]["request"]["reason"],
		Msg.make("army.personnel.militia_stood_down", {"town": f.town}))
	assert_eq(Words.text(repo, s, s.military_events[code + ":stood_down"]["request"]["reason"]),
		"militia of %s stood down" % String(repo.burgs[f.town]["label"]))
	assert_eq(MilitaryBootstrap.integrity_error(repo, s), "", "the personnel model holds")
	assert_eq(TownMilitia.stand_down(repo, s), [], "once")


func test_stand_down_waits_for_the_battle() -> void:
	var f := _foreign()
	var s: GameState = f.s
	s.battles.append({"id": 999, "att": [f.unit], "def": [f.code], "town": f.town})
	s.sieges.erase(f.id)
	assert_eq(TownMilitia.stand_down(repo, s), [], "not while it fights")
	assert_true(s.foes.has(f.code))
	s.battles.clear()
	assert_eq(TownMilitia.stand_down(repo, s).size(), 1, "once the battle is over")
	assert_false(s.foes.has(f.code))


func test_captives_keep_the_unit_row() -> void:
	var f := _foreign()
	var s: GameState = f.s
	var code: String = f.code
	MilitaryRoster.transfer_units(repo, s, "test:taken",
		[{"unit_code": code, "from": "fit", "to": "captured_current", "count": 5}], "test: five taken")
	s.sieges.erase(f.id)
	TownMilitia.stand_down(repo, s)
	assert_true(s.army_roster.has(code) and s.military_rosters.has(code), "kept for its captives")
	assert_eq(ArmySystem.fit_count(repo, s, code), 0, "the rest released")
	assert_eq(int(s.military_cohorts[code + ":commoner"]["captured_current"]), 5)
	assert_eq(TownMilitia.stand_down(repo, s), [], "nothing more to release")


func test_fall_stands_the_militia_down() -> void:
	var f := _crown_town()
	var s: GameState = f.s
	var code := String((f.rec as Dictionary)["militia"][0])
	(f.rec as Dictionary)["progress"] = 1000
	var events := SiegeSystem.settle_day(repo, s, [])
	var fallen := events.filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "siege_fallen")
	assert_eq(fallen.size(), 1, "the town falls")
	assert_eq(int(fallen[0]["garrison_out"]), 0, "the militia marches nowhere")
	assert_false(s.regiments.has(code) or s.army_roster.has(code), "it stood down")
	assert_eq(events.filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == "militia_stood_down").size(), 1)


func test_militia_round_trips_the_save() -> void:
	var f := _foreign()
	var s2 := GameState.from_dict((f.s as GameState).to_dict())
	assert_eq(TownMilitia.town_of(s2, f.code), f.town)
	assert_eq(s2.sieges[f.id]["militia"], [f.code])
	assert_true(s2.army_roster.has(f.code) and s2.military_rosters.has(f.code))


## --- militia never march ----------------------------------------------------

func test_militia_never_march() -> void:
	var f := _crown_town()
	var s: GameState = f.s
	var code := String((f.rec as Dictionary)["militia"][0])
	var actions := ActionSystem.new(repo)
	var home: Vector2 = ArmyRoute.position_of(repo, s, Units.row(repo, code, s))
	for kind: String in ["ARMY_MARCH", "ARMY_SEAT"]:
		var req := ActionRequest.new()
		req.action_code = kind
		req.params = {"regiment": code, "x": home.x + 40.0, "y": home.y}
		assert_eq(actions.validate(req, s), Msg.make("order.refused.militia_stays"), kind + " refused")
	var at := Play.town_m(repo, f.town)
	var shown := ArmyTasks.preview(repo, s, repo.resolve_realm("player_realm"), {"kind": "search",
		"unit_codes": [code], "center_x_m": at.x, "center_y_m": at.y, "radius_m": 5000})
	assert_false(bool(shown["ok"]))
	assert_eq(shown["reason"], Msg.make("order.refused.militia_stays"), "no area task either")


## --- a beaten militia breaks up ----------------------------------------------

func test_a_beaten_militia_breaks_up_instead_of_marching() -> void:
	var f := _crown_town()
	var s: GameState = f.s
	var code := String((f.rec as Dictionary)["militia"][0])
	var foe := String(EnemyAi.regiments_of(s, f.main)[0])
	var fit := ArmySystem.fit_count(repo, s, code)
	var battle := {"id": 999, "att": [foe], "def": [code], "town": "", "place_x_m": 0, "place_y_m": 0}
	s.battles.append(battle)
	assert_false(BattleRetreat.start_retreat(repo, s, code, battle), "it withdraws nowhere")
	assert_ne(String(s.regiments[code]["order"]), ArmySystem.ORDER_MARCH, "and never marches")
	assert_eq(ArmySystem.fit_count(repo, s, code), 0, "its men go home")
	assert_gt(fit, 0)
	assert_eq(Words.text(repo, s, s.military_events[code + ":broke"]["request"]["reason"]),
		"militia of %s broke" % String(repo.burgs[f.town]["label"]))
	assert_eq(BattleRetreat.exit_why(repo, s, code, 0), "broken", "the battle reads it broken")
	assert_eq(TownMilitia.disperse(repo, s, code), 0, "once")
	assert_eq(MilitaryBootstrap.integrity_error(repo, s), "", "the personnel model holds")


## --- the letter of the day it stands down --------------------------------------

## The day's letter is written after the siege's end: the enemy's militia is off
## the roster by then, and is still named, still the enemy's, its losses told as
## an estimate and never as ours. The same once the battle has gone on without it.
func test_the_letter_knows_a_militia_that_has_stood_down() -> void:
	for ended: bool in [true, false]:
		repo = SuiteData.repo()
		var f := _foreign()
		var s: GameState = f.s
		var code: String = f.code
		var name := String(s.army_roster[code]["label"])
		var battle := {"id": 999, "att": [f.unit], "def": [code], "town": f.town, "place_x_m": 0, "place_y_m": 0, "rounds": 1}
		BattleReport.enroll(s, battle, f.unit, "att")
		BattleReport.enroll(s, battle, code, "def")
		s.battles.append(battle)
		var left := [{"code": code, "why": "broken"}]
		var row := {"dead": 7, "wounded": 0, "morale": 0, "reason": ""}
		var events := [{"kind": "round", "battle_id": 999, "round": 1, "tier": "", "att": [f.unit], "def": [code],
			"results": {f.unit: row.merged({"dead": 3}, true), code: row}, "left": left,
			"town": f.town, "place_x_m": 0, "place_y_m": 0}]
		if ended:
			events.append({"kind": "end", "battle_id": 999, "why": "withdrawn", "winner": "", "rounds": 1, "att": [f.unit], "def": [],
				"left": left, "town": f.town, "place_x_m": 0, "place_y_m": 0})
			BattleReport.snapshot(repo, s, 999)
			s.battles.clear()
		else:
			BattleReport.leave(s, battle, code)
			battle["def"] = []
		s.sieges.erase(f.id)
		assert_eq(TownMilitia.stand_down(repo, s).size(), 1)
		assert_false(s.foes.has(code) or s.army_roster.has(code), "gone before the letter")
		var facts: Array = MissiveWriter.battle_report(repo, s, events)["facts"]
		var by_key := {}
		for fact: Dictionary in facts:
			by_key[String(fact["key"])] = fact["text"]
		var told: Dictionary = by_key["round@999.1"]["params"]
		assert_eq(int(told["own_dead"]), 3, "its dead are not ours")
		assert_false(by_key.has("loss@999.1." + code), "no exact losses of the enemy's")
		assert_eq(by_key["left@999.1." + code]["params"]["unit"], name)
		if ended:
			assert_eq(by_key["end@999"]["key"], "letter.battle.battle_end_withdrawn", "the enemy drew off, not we")
			assert_eq(String(s.battle_records["999"]["participants"].filter(
				func(p: Dictionary) -> bool: return p["code"] == code)[0]["label"]), name)
		else:
			var record := BattleReport.snapshot(repo, s, 999)
			assert_eq(String(record["participants"].filter(
				func(p: Dictionary) -> bool: return p["code"] == code)[0]["label"]), name, "and in the battle's record")


## A contact that came to no battle has no record of it: its event says who met.
func test_the_letter_of_a_declined_contact_knows_the_militia() -> void:
	var f := _foreign()
	var s: GameState = f.s
	var code: String = f.code
	var name := String(s.army_roster[code]["label"])
	var events: Array = []
	var closed := PackedByteArray()
	closed.resize(500 * 500)
	closed.fill(MarchPath.WATER)
	MarchPath.use(repo, MarchPath.build(repo, 500, 500, 10000, closed))   # no ground to draw up on
	assert_false(BattleContacts.start_battle(repo, s, f.unit, code, "", events))
	MarchPath.forget()
	assert_eq(String(events[0]["kind"]), "declined")
	s.sieges.erase(f.id)
	TownMilitia.stand_down(repo, s)
	assert_false(s.army_roster.has(code), "gone before the letter")
	var letter := MissiveWriter.battle_report(repo, s, events)
	var told: Dictionary = letter["facts"][0]["text"]["params"]
	assert_true(name in [told["att"], told["def"]], str(told))
	assert_eq(String(letter["subject"]["code"]), String(f.unit), "about our regiment, not theirs")


## A battle under way in a save from before its entries said who they are.
func test_an_older_saves_battle_learns_who_its_units_are() -> void:
	var f := _foreign()
	var s: GameState = f.s
	var battle := {"id": 999, "att": [f.unit], "def": [f.code]}
	BattleReport.enroll(s, battle, f.code, "def")
	var entry: Dictionary = battle["unit_entries"][f.code]
	var was := entry.duplicate(true)
	entry.erase("label")
	entry.erase("realm")
	s.battles.append(battle)
	BattleReport.ensure(s)
	assert_eq(battle["unit_entries"][f.code], was)


## Forty of the host's men taken by the militia of a crown town: {s, town, main, rec, code}.
func _crown_town_with_prisoners() -> Dictionary:
	var f := _crown_town()
	var s: GameState = f.s
	f["code"] = String(f.rec["militia"][0])
	var foe := String(EnemyAi.live_regiments(repo, s, f.main)[0])
	var cohort: String = UnitRoster.cohort_ids_of(s, foe).filter(func(id: String) -> bool:
		return s.military_cohorts[id].identity == "commoner")[0]
	var taken := PrisonerSystem.capture(repo, s, {"capture_id": "test", "participants": {f.code: 1},
		"changes": [{"cohort_id": cohort, "from": "fit", "to": "captured_current", "count": 40}], "reason": "test: forty taken"})
	assert_false(taken.has("error"), str(taken))
	for c: String in s.regiments:
		if c != f.code:
			Play.place(repo, s, c, Play.town_m(repo, f.town) + Vector2i(500000, 0), ArmySystem.ORDER_GARRISON)
	return f


## The lines a day of the sieges tells the king, as their message keys, and the words of them all.
func _told(s: GameState, events: Array) -> Dictionary:
	var facts: Array = MissiveWriter.battle_report(repo, s, SiegeSystem.news(events))["facts"]
	return {"keys": facts.map(func(fact: Dictionary) -> String: return Msg.key_of(fact["text"]).trim_prefix("letter.battle.")),
		"text": "\n".join(facts.map(func(fact: Dictionary) -> String: return Words.text(repo, s, fact["text"])))}


## A town falls, and the king reads what became of the prisoners its militia held: kept by a regiment
## of his at the town, or gone free with nobody to guard them.
func test_a_fallen_towns_prisoners_are_told_of() -> void:
	for beside: bool in [true, false]:
		var f := _crown_town_with_prisoners()
		var s: GameState = f.s
		var keeper := String(Play.land_regiments(repo)[0])
		if beside:
			Play.place(repo, s, keeper, Play.town_m(repo, f.town), ArmySystem.ORDER_GARRISON)
		f.rec["progress"] = 1000
		var told := _told(s, SiegeSystem.settle_day(repo, s, []))
		assert_ne(SiegeSystem.holder_of(repo, s, f.town), repo.resolve_realm("player_realm"), "the town is lost")
		assert_has(told.keys, "militia_fallen_handed" if beside else "militia_fallen_freed")
		assert_string_contains(told.text, "40 in all")
		if beside:
			assert_string_contains(told.text, String(Units.row(repo, keeper, s)["label"]))
		assert_eq(PrisonerSystem.held_counts(s, keeper)["total"], 40 if beside else 0, "as the letter says")
		assert_false("militia_stood_down" in _kinds(SiegeSystem.settle_day(repo, s, [])), "told once")


## A militia beaten on the walls loses its prisoners to the victor before the town falls; some of its
## own men are taken, so its record stays. The king is told all the same, and once.
func test_prisoners_freed_by_the_enemy_are_told_of_when_the_town_falls() -> void:
	var f := _crown_town_with_prisoners()
	var s: GameState = f.s
	var foe := String(EnemyAi.live_regiments(repo, s, f.main)[0])
	MilitaryRoster.transfer_units(repo, s, "test:taken",
		[{"unit_code": f.code, "from": "fit", "to": "captured_current", "count": 5}], "test: five taken")
	TownMilitia.disperse(repo, s, f.code)
	var battle := {"id": 999, "att": [foe], "def": [f.code], "town": f.town, "rounds": 1}
	assert_false(BattleSystem.settle_defeated_holders(repo, s, battle).has("error"))
	f.rec["progress"] = 1000
	var told := _told(s, SiegeSystem.settle_day(repo, s, []))
	assert_has(told.keys, "militia_fallen_lost")
	assert_string_contains(told.text, "40 in all")
	assert_true(s.army_roster.has(f.code), "kept for its captives")
	assert_false("militia_stood_down" in _kinds(SiegeSystem.settle_day(repo, s, [])), "told once")


## The fall of a town whose militia held nobody says nothing of prisoners.
func test_a_fallen_town_with_no_prisoners_says_nothing_of_them() -> void:
	var f := _crown_town()
	f.rec["progress"] = 1000
	var told := _told(f.s, SiegeSystem.settle_day(repo, f.s, []))
	assert_has(told.keys, "siege_fallen_slain")
	assert_false((told.keys as Array).any(func(key: String) -> bool: return key.begins_with("militia_")))


func _kinds(events: Array) -> Array:
	return events.map(func(e: Dictionary) -> String: return String(e["kind"]))


## A militia goes home, its prisoners do not: the regiment at the town keeps them, and with none
## there they are free the same day.
func test_prisoners_of_a_militia_pass_to_the_regiment_at_the_town() -> void:
	for beside: bool in [true, false]:
		var f := _crown_town_with_prisoners()
		var s: GameState = f.s
		var code: String = f.code
		var cohort: String = s.prisoner_batches.values()[0]["source_cohort"]
		var keeper := String(Play.land_regiments(repo)[0])
		if beside:
			Play.place(repo, s, keeper, Play.town_m(repo, f.town), ArmySystem.ORDER_GARRISON)
		var crown := repo.resolve_realm("player_realm")
		s.king_state["battle_reports"] = [{"custody": BattlePresentation.custody_observations(repo, s, crown)}]
		assert_eq(BattlePresentation.prisoner_view(repo, s, crown)["current_count"], 40)
		s.sieges.clear()
		var letter := MissiveWriter.battle_report(repo, s, SiegeSystem.news(TownMilitia.stand_down(repo, s)))
		assert_false(s.regiments.has(code), "the militia is gone")
		var told := Words.text(repo, s, letter["facts"][0]["text"])
		assert_string_contains(told, "40", "the crown is told of its prisoners")
		assert_string_contains(told, String(Units.row(repo, keeper, s)["label"]) if beside else "let go")
		PrisonerSystem.settle_unguarded(repo, s)
		assert_eq(PrisonerSystem.held_counts(s, keeper)["total"], 40 if beside else 0)
		assert_eq(int(s.military_cohorts[cohort].captured_current), 40 if beside else 0, "nobody is held by a unit that is gone")
		assert_eq(BattlePresentation.prisoner_view(repo, s, crown)["current_count"], 40 if beside else 0, "and the crown's list says so")
