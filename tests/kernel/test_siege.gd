extends GutTest
const People := preload("res://tests/fixtures/military_people.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const RunDir := preload("res://tests/run_dir.gd")
const Play := preload("res://tests/invasion_play.gd")
## The siege: a host in
## SIEGE wears a garrisoned town down a day at a time (SiegeSystem.step),
## storms it every siege_assault_days through an ordinary town battle, starves
## it faster once its stores are spent, takes it at 1000 (or with its garrison
## gone to the last man) — the province and the town's manor change hands with
## a reason, the host HOLDs it — and lifts the siege when beaten, hungry, or
## when the town is no longer the crown's. A relief force in the open fights
## the besiegers; the garrison waits for the assault. Sieges are placed by hand
## for the rules and played on the real day loop for the whole of it.
## A test makes its campaign before it tunes the siege's rules, which the opening does
## not read: SuiteData then hands every test a copy of one campaign.

var repo: DataRepository


func before_each() -> void:
	repo = Play.open_on_invasion(SuiteData.repo())
	Weather.forget()


## --- helpers ----------------------------------------------------------------

## The player's land units, in code order.
func _mine() -> Array:
	return Play.land_regiments(repo)


func _host(role: String) -> String:
	return Play.host(repo, role)


func _town_m(town: String) -> Vector2i:
	return Play.town_m(repo, town)


func _place(s: GameState, code: String, at: Vector2i, order: String) -> void:
	Play.place(repo, s, code, at, order)


## A town the campaign opens with one of the player's units on its seat that
## is not the depot (so a dry garrison could be fed from elsewhere): [town, unit].
func _town_and_garrison(s: GameState) -> Array:
	var dep := TownStores.depot(repo, s)
	for c: String in _mine():
		var t := ArmyGround.seated_in(repo, s, c)
		if t != "" and t != dep:
			return [t, c]
	return ["", ""]


## A siege by hand on the campaign `s`: the town's garrison is `garrison`
## (every other regiment of the player's sent off its quarters), `host`'s
## columns stand at the town's point, its mind SIEGE on the town. Returns the town.
func _besiege(s: GameState, host: String, garrison: Array) -> String:
	# Hand-placed hosts deploy round the town's point: open ground, as battle rows need it legal.
	repo = SuiteData.open_country(repo)
	var town := String(_town_and_garrison(s)[0])
	assert_ne(town, "", "the pack quarters a regiment in a town of its own")
	var at := _town_m(town)
	# every other regiment stands at the depot, out of the siege's way
	var away := _town_m(TownStores.depot(repo, s))
	for c: String in s.regiments.keys():
		if not c in garrison:
			_place(s, c, away, ArmySystem.ORDER_STANDBY)
	for c: String in garrison:
		_place(s, c, at, ArmySystem.ORDER_GARRISON)
	for c: String in EnemyAi.regiments_of(s, host):
		_place(s, c, at, ArmySystem.ORDER_GARRISON)
	var mind: Dictionary = s.ai_hosts[host]
	mind["mode"] = "SIEGE"
	mind["target_kind"] = "town"
	mind["target_id"] = town
	EnemyHostMarch.ensure_deployments(repo, s)
	assert_eq(EnemyAi.garrison_of(repo, s, town), garrison, "the garrison is the test's")
	return town


## The host's columns attack as infantry: a ranged column only defends at close contact.
func _attack_on_foot(s: GameState, codes: Array) -> void:
	for c: String in codes:
		Units.record(s, c)["battle_plan"] = "attack"
		for arm: String in repo.world_table("military", "unit_types"):
			s.army_roster[c][arm] = "0"
		s.army_roster[c].infantry = str(ArmySystem.fit_count(repo, s, c))


## A campaign with the town's stores full (no hunger in the town).
func _stocked(s: GameState, town: String) -> void:
	TownStores.add(s, town, "crown", 100000)
	TownStores.sync_metrics(repo, s)


func _of(events: Array, kind: String) -> Array:
	return events.filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) == kind)


## The host_mode events (EnemyAi.set_mode's) among `events` turning `host` to `mode`.
func _modes(events: Array, host: String, mode: String) -> Array:
	return events.filter(func(e: Dictionary) -> bool:
		return String(e.get("type", "")) == "host_mode" and String(e["host"]) == host and String(e["mode"]) == mode)


## The pack's outcome row `tier` as the ONLY row, for every eff: a played
## assault's every round is that tier.
func _only_tier(tier: String) -> void:
	var row: Dictionary = {}
	for r: Dictionary in repo.battle_outcomes:
		if String(r["tier"]) == tier:
			row = r.duplicate()
	assert_false(row.is_empty(), "the pack has a tier " + tier)
	row["eff_min"] = 0
	row["eff_max"] = 1000
	repo.battle_outcomes.clear()
	repo.battle_outcomes.append(row)


## Plays an assault's day on the hand-made siege: the flag up, the day's
## battles, then the siege's day on their REAL events. The garrison holds
## (stance hold: it never leaves on the odds). Returns [battle events, siege events].
func _storm(s: GameState, main: String, g: String) -> Array:
	s.regiments[g]["stance"] = "hold"
	SiegeRecord.ensure_for(repo, s, main)["assault"] = 1
	var fight := BattleSystem.settle_day(repo, s)
	return [fight, SiegeSystem.settle_day(repo, s, fight)]


## The manors a capture of `town` takes: its own, and its province's within
## siege_capture_radius_km of the town's point, in cell order.
func _taken_cells(s: GameState, town: String) -> Array:
	var at := _town_m(town)
	var prov := String(repo.burgs[town]["province_code"])
	var r := int(round(repo.bal("siege_capture_radius_km") * 1000.0))
	var own := EnemyTargets.target_cell(repo, s, "town", town)
	var protected: Array = []
	for other: String in repo.burgs:
		if other != town:
			protected.append(EnemyTargets.target_cell(repo, s, "town", other))
	var out: Array = []
	for c: int in MapManors.manors_of_province(repo, prov, s):
		var m := ArmyRoute.pack_to_metres(repo, MapTerrain.cell_center(repo, repo.cells[c]))
		var dx := m.x - at.x
		var dy := m.y - at.y
		if c == own or (c not in protected and dx * dx + dy * dy <= r * r):
			out.append(c)
	out.sort()
	return out


## --- the day's wearing down --------------------------------------------------

func test_siege_step() -> void:
	# 100 x 3000 / (3000 + 1000) = 75
	assert_eq(SiegeSystem.step(3000, 1000, 100), 75)
	assert_eq(SiegeSystem.step(0, 0, 100), 0, "no power on either side: nothing")
	# 40 x 1000 / 1000 = 40: an undefended wall gives the whole rate
	assert_eq(SiegeSystem.step(1000, 0, 40), 40)
	# 100 x 1 / 3 = 33.3 -> 33, rounded down
	assert_eq(SiegeSystem.step(1000, 2000, 100), 33)


func test_day_gain_with_hunger() -> void:
	# fed: the step; starving: the step + step x 500 / 1000 = 75 + 37
	assert_eq(SiegeSystem.day_gain(3000, 1000, 100, false, 500), 75)
	assert_eq(SiegeSystem.day_gain(3000, 1000, 100, true, 500), 112)
	assert_eq(SiegeSystem.day_gain(0, 0, 100, true, 500), 0)


func test_progress_accumulates_daily() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_rate"] = 100.0
	repo.balance["siege_assault_days"] = 99.0
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	_stocked(s, town)
	var att := SiegeSystem.attack_power(repo, s, town)
	var def := SiegeSystem.defend_power(repo, s, town)
	var expect := 0
	for c: String in EnemyAi.live_regiments(repo, s, main):
		expect += ArmyPower.power(repo, s, c, "attack")
	assert_eq(att, expect, "the besiegers' power: their columns' attack")
	assert_eq(def, ArmyPower.power(repo, s, g, "defend"), "the garrison's: its defence, the town's works in it")
	assert_gt(att, 0)
	assert_gt(def, 0)
	var gain := SiegeSystem.step(att, def, 100)
	assert_gt(gain, 0)
	gut.p("attack %d, defence %d: %d a day" % [att, def, gain])
	var first := SiegeSystem.settle_day(repo, s, [])
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), gain, "the first day")
	assert_eq(_of(first, "siege_begin").size(), 1, "the siege begins, once")
	var day: Dictionary = _of(first, "siege_day")[0]
	assert_eq([int(day["attack"]), int(day["defend"]), int(day["gain"]), bool(day["starving"])],
		[att, def, gain, false], "the day's figures ride in its event")
	SiegeSystem.settle_day(repo, s, [])
	var third := SiegeSystem.settle_day(repo, s, [])
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 3 * gain, "a day's gain each day")
	assert_eq(int(SiegeSystem.record_of(s, main).get("days", 0)), 3)
	assert_eq(_of(third, "siege_begin").size(), 0, "begun only once")
	assert_eq(s.territory_log.size(), 0, "nothing changes hands")


func test_starving_town_speeds_the_siege() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_rate"] = 100.0
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	s.town_stock.erase(town)
	var carried := GameState.from_dict(s.to_dict())
	assert_gt(int(carried.regiments[g]["supplies"]), 0, "the garrison carries its own")
	assert_false(SiegeSystem.starving(repo, carried, town),
		"empty stores, but the garrison still eats what it carries: no hunger yet")
	s.regiments[g]["supplies"] = 0
	var fed := GameState.from_dict(s.to_dict())
	_stocked(fed, town)
	assert_true(SiegeSystem.starving(repo, s, town), "stores spent AND the garrison's own: the town starves")
	assert_false(SiegeSystem.starving(repo, fed, town), "a stocked town does not")
	var gain := SiegeSystem.step(SiegeSystem.attack_power(repo, s, town), SiegeSystem.defend_power(repo, s, town), 100)
	var ev := SiegeSystem.settle_day(repo, s, [])
	SiegeSystem.settle_day(repo, fed, [])
	@warning_ignore("integer_division")
	var hungry := gain + gain * int(repo.bal("siege_starve_bonus_permille")) / 1000
	assert_eq(int(SiegeSystem.record_of(fed, main).get("progress", 0)), gain, "fed: the step")
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), hungry, "starving: the step and the bonus")
	assert_gt(hungry, gain)
	assert_eq(_of(ev, "siege_starving").size(), 1, "the town's hunger is news")
	assert_eq(_of(SiegeSystem.settle_day(repo, s, []), "siege_starving").size(), 0, "once")


func test_a_besieged_garrison_is_fed_only_by_its_town() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	s.town_stock.erase(town)
	s.regiments[g]["supplies"] = 0
	var free := GameState.from_dict(s.to_dict())
	free.ai_hosts[main]["mode"] = "ADVANCE"
	assert_true(SiegeSystem.besieged(repo, s, town))
	assert_false(SiegeSystem.besieged(repo, free, town))
	SupplyLines.day_step(repo, free)
	SupplyLines.day_step(repo, s)
	assert_gt(int(free.regiments[g]["supplies"]), 0, "unbesieged, the depot feeds a dry town's garrison")
	assert_eq(int(s.regiments[g]["supplies"]), 0, "besieged, nothing comes in from outside")


## --- the assault (the ordinary town battle) -------------------------

func test_assault_cadence() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_assault_days"] = 3.0
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	_stocked(s, town)
	for n in 2:
		assert_eq(BattleSystem.settle_day(repo, s), [], "no assault on day %d" % (n + 1))
		SiegeSystem.settle_day(repo, s, [])
		assert_eq(int(SiegeSystem.record_of(s, main).get("assault", 0)), 0, "not armed after day %d" % (n + 1))
	assert_eq(BattleSystem.settle_day(repo, s), [], "nor on day 3: the siege's third day arms the next")
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(int(SiegeSystem.record_of(s, main).get("assault", 0)), 1, "armed after siege_assault_days days")
	var fight := BattleSystem.settle_day(repo, s)
	var starts := _of(fight, "start")
	assert_eq(starts.size(), 1, "the assault is a battle")
	if starts.is_empty():
		return
	assert_eq(String(starts[0]["town"]), town, "fought at the town")
	assert_true(g in (starts[0]["def"] as Array), "against its garrison")
	SiegeSystem.settle_day(repo, s, fight)
	var running := not BattleSystem.battle_of(s, g).is_empty()
	assert_eq(int(SiegeSystem.record_of(s, main).get("assault", 0)), 1 if running else 0,
		"the flag stands while the assault's battle lasts, and no longer")


func test_an_assault_with_no_battle_is_tried_again_and_never_sticks() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_assault_days"] = 1.0
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	_stocked(s, town)
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(int(SiegeSystem.record_of(s, main).get("assault", 0)), 1, "armed")
	# An owed assault waits for physical contact, without an immunity timer.
	for code: String in EnemyAi.regiments_of(s, main):
		_place(s, code, _town_m(town) + Vector2i(0, 1000000), ArmySystem.ORDER_GARRISON)
	assert_eq(BattleSystem.settle_day(repo, s), [], "no battle while attackers remain outside contact")
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(int(SiegeSystem.record_of(s, main).get("assault_due", 0)), 1, "the assault is still owed")
	for n in 2:
		s.day += 1
		assert_eq(BattleSystem.settle_day(repo, s), [], "day %d outside contact: still none" % (n + 1))
	s.day += 1
	for code: String in EnemyAi.regiments_of(s, main):
		_place(s, code, _town_m(town), ArmySystem.ORDER_GARRISON)
	var fight := BattleSystem.settle_day(repo, s)
	assert_eq(_of(fight, "start").size(), 1, "tried again once attackers reach the garrison")
	# the siege ends: no flag outlives it
	EnemyAi.set_mode(s, main, "RETREAT", "test: gone home", [])
	SiegeSystem.settle_day(repo, s, fight)
	assert_eq(int(SiegeSystem.record_of(s, main).get("assault", 0)), 0, "no flag on a host that left")
	assert_eq(int(SiegeSystem.record_of(s, main).get("assault_due", 0)), 0)


## A checked assault (data/battle/battle_outcomes.csv `siege` repulsed: the pack's
## attacker_checked) costs the besieger siege_assault_fail_permille — read
## from the REAL round the day's battle fought.
func test_checked_assault_lowers_progress() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_rate"] = 100.0
	_only_tier("attacker_checked")
	assert_eq(String(repo.battle_outcomes[0].get("siege", "")), "repulsed", "the tier's siege effect is data")
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	_stocked(s, town)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 500
	var fail := int(repo.bal("siege_assault_fail_permille"))
	assert_gt(fail, 0, "a failed assault costs the besieger")
	var r := _storm(s, main, g)
	var rounds := _of(r[0], "round")
	assert_eq(rounds.size(), 1, "the assault fought a round today")
	assert_eq(String(rounds[0]["tier"]), "attacker_checked")
	assert_eq(_of(r[0], "end").size(), 0, "and goes on: no end event to read")
	# the round's gain is taken on the powers AFTER the round's losses
	var gain := SiegeSystem.step(SiegeSystem.attack_power(repo, s, town), SiegeSystem.defend_power(repo, s, town), 100)
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 500 - fail + gain, "500 - fail, then the day's gain")
	var rep := _of(r[1], "siege_repulsed")
	assert_eq(rep.size(), 1, "the check is news")
	if not rep.is_empty():
		assert_eq(int(rep[0]["lost"]), fail)
	# a check never takes the progress below 0
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 10
	s.day += 1
	var r2 := _storm(s, main, g)
	gain = SiegeSystem.step(SiegeSystem.attack_power(repo, s, town), SiegeSystem.defend_power(repo, s, town), 100)
	assert_eq(_of(r2[0], "round").size(), 1)
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), gain, "held at 0, then the day's gain")


func test_a_standoff_assault_changes_nothing() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_rate"] = 100.0
	_only_tier("stalemate")
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	_stocked(s, town)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 500
	var r := _storm(s, main, g)
	assert_eq(_of(r[0], "round").size(), 1)
	var gain := SiegeSystem.step(SiegeSystem.attack_power(repo, s, town), SiegeSystem.defend_power(repo, s, town), 100)
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 500 + gain, "a standoff: the day's gain alone")
	assert_eq(_of(r[1], "siege_repulsed").size(), 0)


func test_routed_defender_adds_the_rest() -> void:
	var s := SuiteData.campaign(repo, 7)
	_only_tier("defender_routed")
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	_besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 120
	var r := _storm(s, main, g)
	assert_eq(String((_of(r[0], "round")[0] as Dictionary)["tier"]), "defender_routed")
	assert_eq(_of(r[1], "siege_fallen").size(), 1, "the garrison broken: the town falls that day")
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")


func test_routed_besiegers_go_home() -> void:
	var s := SuiteData.campaign(repo, 7)
	_only_tier("attacker_routed")
	var main := _host("main")
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 400
	var r := _storm(s, main, g)
	assert_eq(String((_of(r[0], "round")[0] as Dictionary)["tier"]), "attacker_routed")
	EnemyAi.step_day(repo, s)
	assert_eq(String(s.ai_hosts[main]["mode"]), "RETREAT", "routed: the host turns home")
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 0)
	assert_eq(_of(SiegeSystem.settle_day(repo, s, []), "siege_lifted").size(), 1)
	assert_true(EnemyTargets.target_held(repo, s, "town", town), "the town is the crown's")


## --- the fall (manor-level) ------------------------------------------------------

func test_capture_at_1000_takes_the_towns_manors_with_a_reason() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_rate"] = 100.0
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	_stocked(s, town)
	var prov := String(repo.burgs[town]["province_code"])
	var player := repo.resolve_realm("player_realm")
	var cells := _taken_cells(s, town)
	assert_gt(cells.size(), 0, "the town has a manor")
	var before := {}
	for c: int in cells:
		before[c] = MapManors.owner_of(repo, s, c)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 999
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(MapOwnership.owner_of(repo, s, prov), player, "no province moves")
	assert_eq(s.territory_log.size(), 0, "no border moves")
	var town_label := String(repo.burgs[town]["label"])
	var house := MapManors.owner_of(repo, s, EnemyTargets.target_cell(repo, s, "town", town))
	assert_ne(house, String(before[cells[0]]), "the town's manor has a new house")
	for c: int in cells:
		assert_eq(MapManors.owner_of(repo, s, c), house, "manor %d to the raider's house" % c)
		var moved: Array = s.manor_log.filter(func(m: Dictionary) -> bool: return int(m["cell"]) == c)
		assert_eq(moved.size(), 1, "manor %d moved once" % c)
		if moved.size() == 1:
			assert_true(Words.text(repo, s, moved[0]["reason"]).begins_with("taken by "), Words.text(repo, s, moved[0]["reason"]))
			assert_true(Words.text(repo, s, moved[0]["reason"]).contains("siege of " + town_label), Words.text(repo, s, moved[0]["reason"]))
	assert_eq(s.manor_log.size(), cells.size(), "only the town's manors")
	assert_false(EnemyTargets.target_held(repo, s, "town", town), "an occupied town is no target of the crown's")
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD", "the host holds the town")
	assert_eq(_modes(ev, main, "HOLD").size(), 1, "told as a host_mode, with its why")
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 0, "the siege is over")
	assert_eq(_of(ev, "siege_fallen").size(), 1, "the fall is news")
	assert_eq(String(s.regiments[g]["order"]), ArmySystem.ORDER_MARCH, "the garrison marches out")
	assert_eq(int(s.regiments[g].get("disengaging", 0)), 1, "unmolested on its way")


func test_hold_host_leaving_liberates_the_manors() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	var cells := _taken_cells(s, town)
	var before := {}
	for c: int in cells:
		before[c] = MapManors.owner_of(repo, s, c)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	# beaten in the town: its columns fall back
	for c: String in EnemyAi.regiments_of(s, main):
		s.foes[c]["disengaging"] = 1
	EnemyAi.step_day(repo, s)
	assert_eq(String(s.ai_hosts[main]["mode"]), "RETREAT", "beaten: home")
	var ev := SiegeSystem.settle_day(repo, s, [])
	for c: int in cells:
		assert_eq(MapManors.owner_of(repo, s, c), before[c], "manor %d back to its house" % c)
		var mlog: Array = s.manor_log.filter(func(m: Dictionary) -> bool: return int(m["cell"]) == c)
		assert_eq(mlog.size(), 2, "taken and given back")
		if mlog.size() == 2:
			assert_true(Words.text(repo, s, mlog[1]["reason"]).begins_with("liberated"), Words.text(repo, s, mlog[1]["reason"]))
	assert_true(EnemyTargets.target_held(repo, s, "town", town), "the town is the crown's again")
	assert_eq(_of(ev, "siege_liberated").size(), 1, "told")
	assert_eq(_of(SiegeSystem.settle_day(repo, s, []), "siege_liberated").size(), 0, "once")


## A manor of the town that had already left its province's house (the crown
## bought it) goes back to THAT holder when the town is freed, not to the
## province's default house.
func test_liberation_restores_a_non_default_prior_holder() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	var cell: int = _taken_cells(s, town)[0]
	var default := MapManors.default_owner(repo, s, cell)
	var buyer := MapManors.crown(s)
	if buyer == default:
		for p: String in MapOwnership.provinces_of(repo, s, repo.resolve_realm("player_realm")):
			if MapObjects.house_name_of(repo, p) != default:
				buyer = MapObjects.house_name_of(repo, p)
				break
	assert_ne(buyer, default, "a holder other than the province's own")
	assert_true(MapManors.set_owner(repo, s, cell, buyer, "bought before the war"), "the manor changed hands")
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	assert_ne(MapManors.owner_of(repo, s, cell), buyer, "taken")
	assert_eq(String((s.occupations[town]["cells"] as Dictionary).get(str(cell), "")), buyer, "its holder kept")
	for c: String in EnemyAi.regiments_of(s, main):
		s.foes[c]["disengaging"] = 1
	EnemyAi.step_day(repo, s)
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(MapManors.owner_of(repo, s, cell), buyer, "back to the house that held it, not " + default)
	var mlog: Array = s.manor_log.filter(func(m: Dictionary) -> bool: return int(m["cell"]) == cell)
	assert_eq(mlog.size(), 3, "bought, taken, liberated")
	if mlog.size() == 3:
		assert_eq(String(mlog[0]["to"]), buyer)
		assert_true(Words.text(repo, s, mlog[1]["reason"]).begins_with("taken by "), Words.text(repo, s, mlog[1]["reason"]))
		assert_eq(String(mlog[2]["from"]), String(mlog[1]["to"]), "from the raider's house")
		assert_eq(String(mlog[2]["to"]), buyer, "to the buyer")
		assert_true(Words.text(repo, s, mlog[2]["reason"]).begins_with("liberated"), Words.text(repo, s, mlog[2]["reason"]))


## An occupation saved to disk and loaded plays on exactly as the one that
## never stopped: the occupied manors and their holders before survive the
## save, and the host's leaving frees them the same.
func test_save_and_load_mid_occupation_continues_identically() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	var before := {}
	for c: int in _taken_cells(s, town):
		before[c] = MapManors.owner_of(repo, s, c)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD", "occupied")
	var path := RunDir.dir("siege").path_join("mid_occupation.json")
	assert_true(SaveLoad.save_game(s, path), "saved")
	var c := SaveLoad.load_game(path)
	assert_eq(SaveLoad.state_hash(c), SaveLoad.state_hash(s), "the same state loaded")
	assert_eq(c.occupations[town]["cells"], s.occupations[town]["cells"], "the holders before, kept")
	for st: GameState in [s, c]:
		SiegeSystem.settle_day(repo, st, [])  # a day held
		for code: String in EnemyAi.regiments_of(st, main):
			st.foes[code]["disengaging"] = 1
		EnemyAi.step_day(repo, st)
		SiegeSystem.settle_day(repo, st, [])
	assert_eq(String(c.ai_hosts[main]["mode"]), "RETREAT")
	for cell: int in before:
		assert_eq(MapManors.owner_of(repo, c, cell), before[cell], "manor %d freed after the load" % cell)
	assert_eq(SaveLoad.state_hash(c), SaveLoad.state_hash(s), "and the same state after")


## The shipped data/battle/battle_outcomes.csv (the file, not the loaded table) maps
## SiegeSystem's two assault tiers: `breach` on defender_routed, `repulsed` on
## attacker_checked, and no other row moves a siege.
func test_shipped_outcomes_map_breach_and_repulsed() -> void:
	var f := FileAccess.open("res://data/battle/battle_outcomes.csv", FileAccess.READ)
	assert_not_null(f, "the shipped table")
	if f == null:
		return
	var head := f.get_csv_line()
	var tier_at := head.find("tier")
	var siege_at := head.find("siege")
	assert_true(tier_at >= 0 and siege_at >= 0, "tier and siege columns")
	var by_siege := {}
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() <= siege_at or row[tier_at] == "":
			continue
		if row[siege_at] != "":
			by_siege[row[siege_at]] = row[tier_at]
	assert_eq(SiegeSystem.TIER_BREACH, "breach")
	assert_eq(SiegeSystem.TIER_REPULSED, "repulsed")
	assert_eq(by_siege, {"breach": "defender_routed", "repulsed": "attacker_checked"}, "the two siege rows")


func test_hold_host_with_no_column_left_frees_the_town() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	for c: String in EnemyAi.regiments_of(s, main):
		assert_false(People.move(repo, s, c, "fit", "dead", MilitaryRoster.fit(s, c), "slain:" + c).has("error"))
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "RETREAT", "no column left to hold it")
	assert_eq(_modes(ev, main, "RETREAT").size(), 1)
	assert_true(EnemyTargets.target_held(repo, s, "town", town), "liberated")


func test_garrison_slain_to_the_last_man_loses_the_town() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	assert_false(People.move(repo, s, g, "fit", "dead", MilitaryRoster.fit(s, g), "garrison-slain:" + g).has("error"))
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_false(EnemyTargets.target_held(repo, s, "town", town), "no fit man left: the town is taken")
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	var fallen := _of(ev, "siege_fallen")
	assert_eq(fallen.size(), 1)
	if fallen.is_empty():
		return
	assert_eq(int(fallen[0]["garrison_out"]), 0, "no one marched out")
	var text := " ".join((MissiveWriter.battle_report(repo, s, SiegeSystem.news(ev))["facts"] as Array).map(
		func(f: Dictionary) -> String: return Words.text(repo, null, f["text"])))
	assert_false(text.contains("marches out"), "no survivor marches out of a garrison slain: " + text)
	assert_false(text.contains("[missing template"), text)


func test_hold_host_stays_and_is_not_rethought() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	for c: String in EnemyAi.regiments_of(s, main):
		s.foes[c]["supplies"] = 0           # it lives off the town it took
	var before := {}
	for c: String in EnemyAi.regiments_of(s, main):
		before[c] = [int(s.foes[c]["x_m"]), int(s.foes[c]["y_m"]), String(s.foes[c]["order"])]
	s.ai_hosts[main]["think_day"] = -999
	EnemyAi.step_day(repo, s)
	EnemyAi.think_day(repo, s)
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD", "a host holding a town neither thinks nor starves home")
	assert_eq(String(s.ai_hosts[main]["target_id"]), town, "and keeps its town")
	for c: String in EnemyAi.regiments_of(s, main):
		assert_eq([int(s.foes[c]["x_m"]), int(s.foes[c]["y_m"]), String(s.foes[c]["order"])], before[c], c + " stays")


func test_other_hosts_skip_an_occupied_town() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["ai_target_reach_km"] = 1000.0
	var main := _host("main")
	var raiders := _host("raider")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	for c: String in EnemyAi.regiments_of(s, raiders):
		_place(s, c, _town_m(town) + Vector2i(1000, 0), ArmySystem.ORDER_GARRISON)
	s.ai_hosts[raiders]["mode"] = "ADVANCE"
	var ids := func() -> Array:
		return EnemyTargets.candidates(repo, s, raiders).map(func(c: Dictionary) -> String: return String(c["id"]))
	assert_true(town in ids.call(), "the town is a candidate before it falls")
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_false(town in ids.call(), "an occupied town is no other host's target")
	for c: int in _taken_cells(s, town):
		assert_false(str(c) in ids.call(), "nor an occupied manor")


func test_no_double_capture_and_no_progress_after_loss() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	_besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	var manor_moves := s.manor_log.size()
	assert_gt(manor_moves, 0)
	assert_eq(SiegeSystem.capture(repo, s, main), {}, "a town taken is not taken twice")
	s.ai_hosts[main]["mode"] = "SIEGE"           # even a host put back to the siege
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(s.manor_log.size(), manor_moves, "no manor moves twice")
	# a town lost some other way mid-siege: no progress, no capture
	var s2 := SuiteData.campaign(repo, 7)
	var town2 := _besiege(s2, main, [String(_town_and_garrison(s2)[1])])
	SiegeRecord.ensure_for(repo, s2, main)["progress"] = 300
	MapOwnership.set_owner(repo, s2, String(repo.burgs[town2]["province_code"]), repo.resolve_realm("raider_realm"),
		"test: lost elsewhere")
	var ev := SiegeSystem.settle_day(repo, s2, [])
	assert_eq(s2.manor_log.size(), 0, "nothing taken by the siege")
	assert_eq(_of(ev, "siege_day").size(), 0, "no day's progress")
	assert_eq(int(SiegeSystem.record_of(s2, main).get("progress", 0)), 0)
	assert_eq(String(s2.ai_hosts[main]["mode"]), "WITHDRAW")
	assert_eq(_modes(ev, main, "WITHDRAW").size(), 1, "told as a host_mode")


func test_departed_garrison_keeps_siege_intent_until_an_actual_column_reaches_the_gate() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	for code: String in EnemyAi.live_regiments(repo, s, main):
		Play.place(repo, s, code, _town_m(town) + Vector2i(15000, 0), ArmySystem.ORDER_GARRISON)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 300
	s.regiments[g]["order"] = ArmySystem.ORDER_MARCH
	assert_true(SiegeSystem.capture(repo, s, main).is_empty(), "capture itself refuses a remote occupation")
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(_of(ev, "siege_day").size(), 0, "no engineering progress on an empty town")
	assert_eq(s.manor_log.size(), 0, "no remote occupation")
	assert_eq(String(s.ai_hosts[main]["mode"]), "SIEGE")
	assert_eq(String(s.ai_hosts[main]["target_id"]), town)
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 300)
	var moving: Array[String] = []
	for code: String in EnemyAi.live_regiments(repo, s, main):
		if String(s.foes[code]["order"]) == ArmySystem.ORDER_MARCH:
			moving.append(code)
	assert_eq(moving.size(), 1, "one closest available column approaches; other camps hold")
	if moving.is_empty():
		return
	var deployment: Dictionary = s.ai_hosts[main]["deployment"].duplicate(true)
	Play.place(repo, s, moving[0], _town_m(town), ArmySystem.ORDER_GARRISON)
	ev = SiegeSystem.settle_day(repo, s, [])
	assert_eq(_of(ev, "siege_fallen").size(), 1)
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	assert_true(bool(deployment["complete"]))


func test_retaken_town_sends_hold_host_retreating() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	var cell := EnemyTargets.target_cell(repo, s, "town", town)
	var was := MapManors.owner_of(repo, s, cell)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	assert_eq(_of(SiegeSystem.settle_day(repo, s, []), "siege_liberated").size(), 0, "a quiet day in the town")
	MapManors.set_owner(repo, s, cell, was, "test: retaken")
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "RETREAT", "the town's manor is its house's again: home")
	assert_eq(_of(ev, "siege_liberated").size(), 1)
	var home := EnemyAi.home_m(repo, s, main)
	for c: String in EnemyAi.live_regiments(repo, s, main):
		assert_eq(String(s.foes[c]["order"]), ArmySystem.ORDER_MARCH, c + " marches")
		assert_eq(Vector2i(int(s.foes[c]["dest_x_m"]), int(s.foes[c]["dest_y_m"])), home, c + " for home")


func test_capture_mid_assault_ends_the_assault() -> void:
	var s := SuiteData.campaign(repo, 7)
	_only_tier("stalemate")
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	s.regiments[g]["stance"] = "hold"
	SiegeRecord.ensure_for(repo, s, main)["assault"] = 1
	var fight := BattleSystem.settle_day(repo, s)
	assert_eq(_of(fight, "round").size(), 1)
	assert_false(BattleSystem.battle_of(s, g).is_empty(), "the assault goes on")
	var assault_id := int(BattleSystem.battle_of(s, g)["id"])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, fight)
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	for b: Dictionary in s.battles:
		assert_ne(String(b["town"]), town, "no assault goes on in a fallen town")
	assert_true(BattleSystem.battle_of(s, g).is_empty(), "the garrison is out of it")
	assert_true(_of(BattleSystem.settle_day(repo, s), "round").filter(func(event: Dictionary) -> bool:
		return int(event["battle_id"]) == assault_id).is_empty(), "the ended assault never resolves another round")


## --- the besieger lifts the siege -----------------------------------------------

## A lifted siege, once told, leaves no record behind,
## and the next siege of the town opens a fresh one.
func test_lifted_siege_leaves_no_record() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	_stocked(s, town)
	SiegeSystem.settle_day(repo, s, [])
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(SiegeRecord.of_town(s, town), "s1")
	EnemyAi.set_mode(s, main, "RETREAT", "test", [])
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(_of(ev, "siege_lifted").size(), 1, "the lift is told once")
	assert_eq(SiegeRecord.of_town(s, town), "", "no record is left for the town")
	assert_false(s.ai_hosts[main].has("siege_id"))
	s.ai_hosts[main]["mode"] = "SIEGE"
	SiegeRecord.ensure_for(repo, s, main)
	assert_eq(SiegeRecord.of_town(s, town), "s2", "a new siege opens a fresh record")


func test_starving_besieger_retreats() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 400
	SiegeSystem.settle_day(repo, s, [])          # the siege is under way
	SiegeRecord.ensure_for(repo, s, main)["assault"] = 1              # and an assault armed
	for c: String in EnemyAi.regiments_of(s, main):
		s.foes[c]["supplies"] = 0
	EnemyAi.step_day(repo, s)
	assert_eq(String(s.ai_hosts[main]["mode"]), "RETREAT", "a hungry besieger goes home")
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 0, "its siege is over")
	assert_eq(int(SiegeSystem.record_of(s, main).get("assault", 0)), 0, "no assault flag left")
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(_of(ev, "siege_lifted").size(), 1, "the siege lifted is news")
	assert_eq(_of(SiegeSystem.settle_day(repo, s, []), "siege_lifted").size(), 0, "once")
	assert_eq(MapOwnership.owner_of(repo, s, String(repo.burgs[town]["province_code"])),
		repo.resolve_realm("player_realm"))


func test_relief_force_joins_battle_and_can_lift_siege() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 400
	# a battered host: fifty fit men a column
	for c: String in EnemyAi.regiments_of(s, main):
		assert_false(People.move(repo, s, c, "fit", "dead", MilitaryRoster.fit(s, c) - 50, "battered:" + c).has("error"))
	# the relief: three km off the town's point, in the open (no garrison)
	var relief: Array = _mine().filter(func(c: String) -> bool: return c != g).slice(0, 3)
	var at := _town_m(town) + Vector2i(3000, 0)
	for c: String in relief:
		_place(s, c, at, ArmySystem.ORDER_STANDBY)
		assert_eq(ArmyGround.garrison_town(repo, s, c), "", c + " is no garrison")
	_attack_on_foot(s, relief)
	var ev := BattleSystem.settle_day(repo, s)
	var starts := _of(ev, "start")
	assert_eq(starts.size(), 1, "the relief meets the besiegers in the field")
	if starts.is_empty():
		return
	assert_eq(String(starts[0]["town"]), "", "a field battle, not the assault")
	# Contact need not rout a side on its first roll; observe the actual battle.
	for _day: int in range(Calendar.DAYS_PER_TICK):
		if EnemyAi.should_retreat(repo, s, main) != "":
			break
		var absolute := s.absolute_day() + 1
		@warning_ignore("integer_division")
		s.tick = 1 + (absolute - 1) / Calendar.DAYS_PER_TICK
		s.day = 1 + (absolute - 1) % Calendar.DAYS_PER_TICK
		ArmyMarch.march_day(repo, s)
		var today := BattleSystem.settle_day(repo, s)
		WarBeats.settle_day(repo, s, today)
		ev.append_array(today)
	assert_eq(_of(ev, "error"), [], "each observed battle day completes")
	for e: Dictionary in ev:
		for k: String in ["att", "def"]:
			assert_false(g in (e.get(k, []) as Array), "the garrison does not sortie")
		assert_ne(String(e.get("code", "")), g, "nor joins")
	var fell_back := false
	for c: String in EnemyAi.regiments_of(s, main):
		fell_back = fell_back or int(s.foes[c].get("disengaging", 0)) == 1
	assert_true(fell_back, "the battered besiegers are driven off")
	SiegeSystem.settle_day(repo, s, ev)
	EnemyAi.step_day(repo, s)
	assert_eq(String(s.ai_hosts[main]["mode"]), "RETREAT", "beaten: the host turns home")
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), 0, "the siege is lifted")
	assert_eq(_of(SiegeSystem.settle_day(repo, s, []), "siege_lifted").size(), 1)


func test_a_garrison_waits_for_the_assault() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	_besiege(s, main, [g])
	assert_eq(BattleSystem.settle_day(repo, s), [], "besiegers and garrison face each other, no battle")
	SiegeRecord.ensure_for(repo, s, main)["assault"] = 1
	assert_eq(_of(BattleSystem.settle_day(repo, s), "start").size(), 1, "the assault day's battle")


## A supply line into a besieged town is CUT where its road passes a closed
## entry: the line's regiment garrisons the town, its line is flowing from the
## depot, and a besieger holds an entry on its road — the day's step delivers
## nothing, says `cut` by the besiegers' kingdom (the host named), and the
## line flows again once the siege is gone. While the entry stands open the
## line flows.
func test_a_supply_line_into_a_besieged_town_is_cut() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	assert_true(SiegeSystem.besieged(repo, s, town), "besieged")
	var dep := TownStores.depot(repo, s)
	TownStores.add(s, dep, "crown", 100000)
	for k: String in ["crown", "lord", "house"]:
		TownStores.take(s, town, k, 1000000)   # the town itself has nothing left to give
	TownStores.sync_metrics(repo, s)
	s.supply_lines[g] = SupplyLines.new_record(dep, 1000, 1)
	s.supply_lines[g]["state"] = SupplyLines.FLOWING
	s.regiments[g]["supplies"] = 0
	var rec := SiegeRecord.ensure_for(repo, s, main)
	var route := SupplyLines.road_px(repo, s, g, dep)
	@warning_ignore("integer_division")
	var on_road := ArmyRoute.pack_to_metres(repo, route[route.size() / 2])
	rec["entries"] = {"zz_road": {"group": "roads", "x_m": on_road.x, "y_m": on_road.y, "inflow_share": 1000,
		"closed_by": ""}}
	assert_true(SupplyLines.siege_cut(repo, s, g).is_empty(), "an open entry lets the line through")
	rec["entries"]["zz_road"]["closed_by"] = String(EnemyAi.regiments_of(s, main)[0])
	var ev := SupplyLines.day_step(repo, s)
	var cut: Array = ev.filter(func(e: Dictionary) -> bool:
		return String(e["type"]) == "cut" and String(e["regiment"]) == g)
	assert_eq(cut.size(), 1, "the line is cut")
	if cut.size() == 1:
		var kingdom := String(Units.row(repo, EnemyAi.regiments_of(s, main)[0])["kingdom_code"])
		assert_eq(String(cut[0]["by"]), kingdom, "by the besiegers' kingdom")
		assert_eq(String(cut[0].get("host", "")), main, "the host that holds the road")
	assert_eq(String(s.supply_lines[g]["state"]), SupplyLines.CUT)
	assert_eq(int(s.regiments[g]["supplies"]), 0, "nothing came through")
	assert_eq(SupplyLines.day_step(repo, s).filter(func(e: Dictionary) -> bool:
		return String(e["type"]) == "cut").size(), 0, "said once")
	# the host goes home: the road is open again
	EnemyAi.set_mode(s, main, "RETREAT", "test", [])
	var after := SupplyLines.day_step(repo, s)
	assert_eq(after.filter(func(e: Dictionary) -> bool:
		return String(e["type"]) == "restored" and String(e["regiment"]) == g).size(), 1, "restored")
	assert_gt(int(s.regiments[g]["supplies"]), 0, "and it delivers")


## --- a host going home fights no more (RETREAT / WITHDRAW) ------------------------

## The "start" and "round" events among `events`.
func _fighting(events: Array) -> Array:
	return events.filter(func(e: Dictionary) -> bool: return String(e.get("kind", "")) in ["start", "round"])


## Homeward intent leaves columns contactable until they physically separate.
func test_a_homeward_host_remains_exposed_at_the_garrison() -> void:
	var main := _host("main")
	for mode: String in ["RETREAT", "WITHDRAW"]:
		var s := SuiteData.campaign(repo, 7)
		s.tick = 1
		s.day = 20
		var g := String(_town_and_garrison(s)[1])
		_besiege(s, main, [g])
		EnemyAi.set_mode(s, main, mode, "test", [])
		var fight := BattleSystem.settle_day(repo, s)
		assert_eq(_of(fight, "start").size(), 1, mode + " does not prevent physical contact")
		var battle := BattleSystem.battle_of(s, g)
		assert_false(battle.is_empty(), "the withdrawing columns remain in contact")
		if battle.is_empty():
			continue
		assert_eq(BattleOrders.kind(battle, "att"), "retreat")
		for code: String in battle["att"]:
			assert_true(Units.can_fight(repo, s, code), "a homeward survivor is still contactable")
			assert_false(BattleRetreat.separated(repo, s, code, battle["def"]), "retained until actual separation")


## Lifting a siege requests withdrawal without erasing a running field contact.
func test_a_running_assault_withdraws_without_immediate_contact_immunity() -> void:
	var s := SuiteData.campaign(repo, 7)
	_only_tier("stalemate")
	var main := _host("main")
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	_besiege(s, main, [g])
	SiegeRecord.ensure_for(repo, s, main)["days"] = 3
	var first := _storm(s, main, g)
	assert_eq(_of(first[0], "round").size(), 1, "the assault fought its first round")
	assert_eq(s.battles.size(), 1, "and runs on")
	var battle_id := int(s.battles[0]["id"])
	var dead := People.count(s, g, "dead")
	assert_gt(dead, 0, "the first round cost the garrison")
	for code: String in EnemyAi.regiments_of(s, main):
		s.foes[code]["supplies"] = 0
	s.day = 21
	var ai := EnemyAi.step_day(repo, s)
	assert_eq(_modes(ai, main, "RETREAT").size(), 1, "hungry: home")
	var fight := BattleSystem.settle_day(repo, s)
	assert_eq(_of(fight, "end").size(), 0, "homeward intent cannot end contact")
	var battle := BattleSystem.battle_by_id(s, battle_id)
	assert_false(battle.is_empty(), "the same battlefield remains until separation")
	if battle.is_empty():
		return
	assert_eq(BattleOrders.kind(battle, "att"), "retreat")
	for code: String in battle["att"]:
		assert_false(BattleRetreat.separated(repo, s, code, battle["def"]), "no withdrawing survivor teleports out")
	assert_eq(_of(SiegeSystem.settle_day(repo, s, fight), "siege_lifted").size(), 1, "the siege is lifted")
	assert_eq(_of(SiegeSystem.settle_day(repo, s, []), "siege_lifted").size(), 0, "the lift is reported once")
	assert_gte(People.count(s, g, "dead"), dead, "lifting the siege does not roll back casualties")


## Regression: a host BEATEN in a battle still turns RETREAT the next day,
## gives the town back on withdrawal, then pays spoils once after physical
## separation ends the routed battle (RaidSystem).
func test_a_beaten_holding_host_still_pays_spoils_and_frees_the_town() -> void:
	# This hand-made siege stacks every column on one point; clearance has separate movement tests.
	SuiteData.no_clearance(repo)
	repo.balance["battle_spoils_permille"] = 500.0
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	s.tick = 1
	s.day = 20
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	var before := {}
	for c: int in _taken_cells(s, town):
		before[c] = MapManors.owner_of(repo, s, c)
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD", "the town taken")
	s.ai_hosts[main]["plunder"] = 600
	# a fresh regiment of the crown's stands at the town; the foes attack it
	# and the table routs them
	_only_tier("attacker_routed")
	var mine := String(_mine()[0]) if String(_mine()[0]) != g else String(_mine()[1])
	_place(s, mine, _town_m(town) + Vector2i(500, 0), ArmySystem.ORDER_STANDBY)
	_attack_on_foot(s, EnemyAi.regiments_of(s, main))
	s.day = 21
	var fight := BattleSystem.settle_day(repo, s)
	assert_gt(_of(fight, "round").size(), 0, "a battle")
	var battle := BattleSystem.battle_of(s, mine)
	assert_false(battle.is_empty(), "the routed host remains in physical contact")
	if battle.is_empty():
		return
	var battle_id := int(battle["id"])
	var strategic := float(s.metrics["strategic"])
	var spoils: Array = []
	assert_eq(_of(RaidSystem.settle_day(repo, s, fight), "raid_spoils").size(), 0, "spoils wait for a beaten column to leave")
	# Each column that fights breaks; the host is beaten once half of it has.
	while not battle.has("routed_side") and s.day < Calendar.DAYS_PER_TICK:
		s.day += 1
		fight = BattleSystem.settle_day(repo, s)
		spoils.append_array(_of(RaidSystem.settle_day(repo, s, fight), "raid_spoils"))
	assert_eq(String(battle.get("routed_side", "")), "att")
	assert_eq(BattleOrders.kind(battle, "att"), "retreat")
	var beaten_on := s.absolute_day()
	var endings: Array = []
	var liberated: Array = []
	for n in 12:
		var absolute := beaten_on + 1 + n
		@warning_ignore("integer_division")
		s.tick = 1 + (absolute - 1) / Calendar.DAYS_PER_TICK
		s.day = 1 + (absolute - 1) % Calendar.DAYS_PER_TICK
		ArmyMarch.march_day(repo, s)
		var ai := EnemyAi.step_day(repo, s)
		if n == 0:
			assert_eq(_modes(ai, main, "RETREAT").size(), 1, "beaten: home")
		fight = BattleSystem.settle_day(repo, s)
		endings.append_array(_of(fight, "end").filter(func(event: Dictionary) -> bool: return int(event["battle_id"]) == battle_id))
		liberated.append_array(_of(SiegeSystem.settle_day(repo, s, fight), "siege_liberated"))
		spoils.append_array(_of(RaidSystem.settle_day(repo, s, fight), "raid_spoils"))
		if BattleSystem.battle_by_id(s, battle_id).is_empty():
			break
	assert_eq(endings.size(), 1, "the original battlefield ends after actual separation")
	if not endings.is_empty():
		assert_eq(String(endings[0]["why"]), "rout_attacker", "the saved rout cause survives until separation")
	assert_eq(spoils.size(), 1, "the beaten host pays spoils exactly once")
	assert_eq(float(s.metrics["strategic"]), strategic + 300.0, "600 x 500 / 1000")
	assert_eq(_of(RaidSystem.settle_day(repo, s, fight), "raid_spoils").size(), 0, "replaying the terminal battle cannot pay spoils again")
	assert_eq(liberated.size(), 1, "the town is freed once when the holding host withdraws")
	for c: int in before:
		assert_eq(MapManors.owner_of(repo, s, c), before[c], "manor %d back to its house" % c)



## --- the reserve and several hosts ----------------------------------------------

func _with_reserve(s: GameState) -> Array:
	var main := _host("main")
	var reserve := _host("reserve")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	for c: String in EnemyAi.regiments_of(s, reserve):
		_place(s, c, _town_m(town), ArmySystem.ORDER_GARRISON)
	var m: Dictionary = s.ai_hosts[reserve]
	m["mode"] = "SIEGE"
	m["target_kind"] = "town"
	m["target_id"] = town
	EnemyHostMarch.ensure_deployments(repo, s)
	return [main, reserve, town, g]


func test_one_siege_a_town_with_the_reserve_beside_its_main_host() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_rate"] = 100.0
	var r := _with_reserve(s)
	var main: String = r[0]
	var reserve: String = r[1]
	var town: String = r[2]
	_stocked(s, town)
	var att := 0
	for h: String in [main, reserve]:
		for c: String in EnemyAi.live_regiments(repo, s, h):
			att += ArmyPower.power(repo, s, c, "attack")
	assert_eq(SiegeSystem.attack_power(repo, s, town), att, "both hosts' columns press the town")
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(_of(ev, "siege_day").size(), 1, "one siege, not two")
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), SiegeSystem.step(att, SiegeSystem.defend_power(repo, s, town), 100),
		"kept on the main host")
	assert_eq(String(s.ai_hosts[reserve]["siege_id"]), String(s.ai_hosts[main]["siege_id"]), "one record for the town")
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	assert_eq(String(s.ai_hosts[reserve]["mode"]), "HOLD", "the reserve holds the town with it")
	assert_eq(s.manor_log.size(), _taken_cells(s, town).size(), "taken once")


## A siege the reserve began alone is the main host's when it comes up —
## the progress follows the lead, none is left behind on the reserve.
func test_progress_follows_the_lead_host() -> void:
	var s := SuiteData.campaign(repo, 7)
	repo.balance["siege_rate"] = 100.0
	var r := _with_reserve(s)
	var main: String = r[0]
	var reserve: String = r[1]
	var town: String = r[2]
	_stocked(s, town)
	s.ai_hosts[main]["mode"] = "ADVANCE"         # the reserve sits alone
	SiegeSystem.settle_day(repo, s, [])
	SiegeSystem.settle_day(repo, s, [])
	var so_far := int(SiegeSystem.record_of(s, reserve).get("progress", 0))
	assert_gt(so_far, 0, "the reserve keeps the siege while alone")
	assert_eq(int(SiegeSystem.record_of(s, reserve).get("days", 0)), 2)
	s.ai_hosts[main]["mode"] = "SIEGE"           # the main host sits down beside it
	var gain := SiegeSystem.step(SiegeSystem.attack_power(repo, s, town), SiegeSystem.defend_power(repo, s, town), 100)
	var ev := SiegeSystem.settle_day(repo, s, [])
	assert_eq(int(SiegeSystem.record_of(s, main).get("progress", 0)), so_far + gain, "the progress moved to the main host")
	assert_eq(int(SiegeSystem.record_of(s, main).get("days", 0)), 3, "and its days")
	assert_eq(String(s.ai_hosts[reserve]["siege_id"]), String(s.ai_hosts[main]["siege_id"]), "one record for the town")
	assert_eq(_of(ev, "siege_begin").size(), 0, "the same siege, not a new one")
	assert_eq(_of(ev, "siege_lifted").size(), 0)


func test_siege_reserve_follows_its_main_host_home() -> void:
	var s := SuiteData.campaign(repo, 7)
	var r := _with_reserve(s)
	var main: String = r[0]
	var reserve: String = r[1]
	SiegeSystem.settle_day(repo, s, [])
	s.ai_hosts[main]["mode"] = "RETREAT"
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(String(s.ai_hosts[reserve]["mode"]), "RETREAT", "the reserve goes home with its main host")
	var home := EnemyAi.home_m(repo, s, reserve)
	for c: String in EnemyAi.live_regiments(repo, s, reserve):
		assert_eq(Vector2i(int(s.foes[c]["dest_x_m"]), int(s.foes[c]["dest_y_m"])), home, c + " marches home")
	var s2 := SuiteData.campaign(repo, 7)
	var r2 := _with_reserve(s2)
	s2.ai_hosts[String(r2[0])]["mode"] = "WITHDRAW"
	SiegeSystem.settle_day(repo, s2, [])
	assert_eq(String(s2.ai_hosts[String(r2[1])]["mode"]), "WITHDRAW", "and withdraws with it")


## --- the letter ------------------------------------------------------------------

func test_siege_news_is_a_battle_letter_in_fixed_words() -> void:
	var s := SuiteData.campaign(repo, 7)
	_only_tier("attacker_checked")
	var main := _host("main")
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	var ev := SiegeSystem.settle_day(repo, s, [])
	ev.append_array(_storm(s, main, g)[1])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	ev.append_array(SiegeSystem.settle_day(repo, s, []))
	var news := SiegeSystem.news(ev)
	assert_eq(_of(news, "siege_day").size(), 0, "a day's wearing down is no news")
	for k: String in ["siege_begin", "siege_repulsed", "siege_fallen"]:
		assert_eq(_of(news, k).size(), 1, k + " is")
	var m := MissiveWriter.battle_report(repo, s, news)
	assert_eq(String(m["kind"]), "battle")
	assert_eq(String(m["column"]), "credible", "battle news stays credible (2026-10-10)")
	var text := " ".join((m["facts"] as Array).map(func(f: Dictionary) -> String: return Words.text(repo, null, f["text"])))
	assert_eq((m["facts"] as Array).size(), news.size(), "a line an event")
	assert_false(text.contains("[missing template"), text)
	assert_false(text.contains("{"), "every slot filled: " + text)
	assert_true(text.contains(String(repo.burgs[town]["label"])), "names the town")
	assert_true(text.contains(repo.realm_label("raider_realm")), "the raider realm through its slot")
	var fallen: Dictionary = _of(news, "siege_fallen")[0]
	assert_true(text.contains(str(int(fallen["days"]))), "the figures are the events'")


func test_siege_templates_spell_no_kingdom() -> void:
	var lines := _battle_lines()
	var found := 0
	for key: String in lines:
		var line := String(lines[key])
		if not key.begins_with("siege_"):
			continue
		found += 1
		assert_true(line.contains("{raider_realm}") or line.contains("{player_realm}"), "a realm by its slot: " + line)
		for k: Variant in repo.kingdoms:
			var label := String((repo.kingdoms[k] as Dictionary).get("label", ""))
			if label != "":
				assert_false(line.contains(label), "no kingdom spelled: " + line)
	assert_gte(found, 8, "begin, starving, repulsed, fallen, fallen_slain, lifted, undefended, liberated")


## --- the real day loop ---------------------------------------------------------

func _opened(engine: TickEngine) -> GameState:
	return Play.opened_summoned(repo, engine)


func _day(engine: TickEngine, s: GameState) -> void:
	Play.day(engine, s, true)


func _first_appear() -> int:
	return Play.first_appear(repo)


## The day loop to the main host's crossing, its target held from then on, the
## town garrisoned by the units of `n` of the player's pack regiments
## (`weakest`: the smallest first, else the largest first; Play.regiment_units),
## sent there as arrivals (Play.arrive: the seat, then the camp round it).
## [state, town, garrison].
func _invaded(engine: TickEngine, n: int, weakest: bool) -> Array:
	repo.balance["ai_think_days"] = 999.0
	var s := _opened(engine)
	while s.absolute_day() <= _first_appear():
		_day(engine, s)
	var mind: Dictionary = s.ai_hosts[_host("main")]
	assert_eq(String(mind["target_kind"]), "town", "the main host goes for a town")
	var town := String(mind["target_id"])
	var garrison: Array = Play.regiment_units(repo, weakest, n)
	for c: String in garrison:
		Play.arrive(repo, s, c, _town_m(town))
	return [s, town, garrison]


## Plays until the main host's siege ends or `days` have passed; returns
## {begun (absolute day), fell (day), lifted (day), events}.
func _siege_run(engine: TickEngine, s: GameState, days: int) -> Dictionary:
	var main := _host("main")
	var out := {"begun": -1, "fell": -1, "lifted": -1, "events": [], "homeward_reasons": [], "first_homeward": "", "assault_rounds": []}
	var town := String(s.ai_hosts[main]["target_id"])
	for n in days:
		var today := s.absolute_day()
		_day(engine, s)
		for event: Dictionary in engine.day_ai:
			if event.get("type", "") == "host_mode" and event.get("mode", "") in EnemyAi.HOMEWARD and String(out["first_homeward"]) == "":
				out["first_homeward"] = String(event["why"])
			if event.get("type", "") == "host_mode" and event.get("host", "") == main and event.get("mode", "") in EnemyAi.HOMEWARD:
				out["homeward_reasons"].append(String(event["why"]))
		(out["assault_rounds"] as Array).append_array(engine.day_battles.filter(func(event: Dictionary) -> bool:
			return event.get("kind", "") == "round" and event.get("town", "") == town))
		var own_events: Array = engine.day_siege.filter(func(e: Dictionary) -> bool: return String(e.get("town", "")) == town)
		(out["events"] as Array).append_array(own_events)
		for e: Dictionary in own_events:
			var k := String(e.get("kind", ""))
			if k == "siege_begin" and int(out["begun"]) < 0:
				out["begun"] = today
			if k == "siege_fallen":
				out["fell"] = today
			if k == "siege_lifted":
				out["lifted"] = today
		if int(out["begun"]) > 0 and String(s.ai_hosts[main]["mode"]) != "SIEGE":
			break
	return out


func _host_census(state: GameState, garrison: Array) -> Dictionary:
	var equipment: Dictionary = {}
	var fit := 0
	var supplies := 0
	var codes := EnemyAi.regiments_of(state, _host("main"))
	for code: String in codes:
		fit += MilitaryRoster.fit(state, code)
		supplies += int(state.foes[code]["supplies"])
		var unit := Units.row(repo, code, state)
		for arm: String in repo.world_table("military", "unit_types"):
			equipment[arm] = int(equipment.get(arm, 0)) + int(unit.get(arm, 0))
	var defenders := 0
	for code: String in garrison:
		defenders += MilitaryRoster.fit(state, code)
	return {"seed": state.rng.seed_value(), "equipment": equipment, "fit": fit,
		"supplies": supplies, "units": codes.size(), "defenders": defenders}


func _legacy_crew_control() -> Dictionary:
	var actual := repo
	repo = Play.open_on_invasion(SuiteData.repo())
	_only_tier("defender_routed")
	for row: Dictionary in repo.world_table("military", "unit_types").values():
		if row["type"] != "naval":
			row["crew"] = "1"  # the siege control changes land crews; fleets keep legal commander capacity
	var engine := TickEngine.new(repo)
	var setup := _invaded(engine, 1, true)
	var state: GameState = setup[0]
	for code: String in EnemyAi.regiments_of(state, _host("main")):
		var entry: Dictionary = state.foes[code]
		ArmyRoute.apply_hold(entry, "hold", -1, int(entry.get("stance_order_id", 0)) + 1)
	var census := _host_census(state, setup[2])
	census["run"] = _siege_run(engine, state, 25)
	repo = actual
	return census


func _personnel_totals(state: GameState) -> Dictionary:
	var counts := {"initial": 0, "fit": 0, "wounded": 0, "captured_current": 0, "dead": 0, "released": 0}
	for cohort: MilitaryCohort in state.military_cohorts.values():
		for field: String in counts:
			counts[field] += int(cohort[field])
	return counts


func test_a_siege_on_the_day_loop_wears_down_storms_and_takes_the_town() -> void:
	var legacy := _legacy_crew_control()
	_only_tier("defender_routed")
	var engine := TickEngine.new(repo)
	var r := _invaded(engine, 1, true)
	var s: GameState = r[0]
	var town: String = r[1]
	for code: String in EnemyAi.regiments_of(s, _host("main")):
		var entry: Dictionary = s.foes[code]
		ArmyRoute.apply_hold(entry, "hold", -1, int(entry.get("stance_order_id", 0)) + 1)
	var census := _host_census(s, r[2])
	assert_eq(census.seed, legacy.seed, "same seeded scenario")
	assert_eq(census.equipment, legacy.equipment, "crew conversion does not create equipment")
	assert_eq(census.defenders, legacy.defenders, "the weak garrison is unchanged")
	var crew_people := 0
	for arm: String in census.equipment:
		crew_people += int(census.equipment[arm]) * int(repo.world_row("military", "unit_types", arm)["crew"])
	assert_eq(census.fit, crew_people, "actual host cohorts match equipment times crew")
	assert_eq(legacy.fit, (legacy.equipment as Dictionary).values().reduce(func(a: int, b: Variant) -> int: return a + int(b), 0))
	assert_gt(int(legacy.run.fell), 0, "the control is also a weak-garrison victory")
	var before := _personnel_totals(s)
	var first_line := s.world_log.size()
	var run := _siege_run(engine, s, 25)
	var main := _host("main")
	assert_gt(int(run["begun"]), 0, "the host sat down before the town")
	assert_gt((run["assault_rounds"] as Array).size(), 0, "an actual town assault round fought before capture")
	# every day's gain is the hand formula on that day's figures, added up
	var progress := 0
	var rate := int(repo.bal("siege_rate"))
	var bonus := int(repo.bal("siege_starve_bonus_permille"))
	var days := 0
	for e: Dictionary in run["events"]:
		match String(e.get("kind", "")):
			"siege_repulsed":
				progress = maxi(0, progress - int(e["lost"]))
			"siege_day":
				days += 1
				assert_eq(int(e["gain"]), SiegeSystem.day_gain(int(e["attack"]), int(e["defend"]), rate,
					bool(e["starving"]), bonus), "the day's gain is the formula's")
				progress = mini(1000, progress + int(e["gain"]))
				assert_eq(int(e["progress"]), progress, "accumulated day by day")
	assert_gt(days, 0)
	assert_gt(int(run["fell"]), 0, "a weakly held town falls")
	var fell_after := int(run["fell"]) - int(run["begun"]) + 1
	assert_eq(int(run["lifted"]), -1, "the weak garrison falls before the host abandons its siege")
	var after := _personnel_totals(s)
	# another host may sit down before another town meanwhile, and that town's militia rises
	var elsewhere := 0
	for siege: Dictionary in s.sieges.values():
		if String(siege["town"]) == town:
			continue
		for cohort: MilitaryCohort in s.military_cohorts.values():
			if cohort.unit_code in (siege.get("militia", []) as Array):
				elsewhere += cohort.initial
	assert_eq(after.initial, before.initial + elsewhere, "no new personnel in this siege")
	assert_eq(int(after.fit) + int(after.wounded) + int(after.captured_current) + int(after.dead) + int(after.released), int(after.initial))
	var charged_deaths := 0
	for line: Dictionary in s.world_log.slice(first_line):
		var path := String(line.get("path", "")).split(".")
		if path.size() != 4 or path[0] != "economy" or path[1] != "provinces" \
				or not path[3] in MilitaryPopulation.FIELDS or int(line["delta"]) >= 0:
			continue
		var receipt: Dictionary = s.military_events.get(String(line.get("source", "")), {})
		var request: Dictionary = receipt.get("request", {})
		var kind := String(request.get("kind", ""))
		if not kind in ["transition", "transfer_units"]:
			continue
		var moves: Array = request.get("changes" if kind == "transition" else "orders", [])
		if moves.any(func(move: Dictionary) -> bool: return move.get("to", "") == "dead" and int(move.get("count", 0)) > 0):
			charged_deaths -= int(line["delta"])
	assert_eq(charged_deaths, int(after.dead) - int(before.dead), "campaign deaths debit source population once")
	for entry: Dictionary in s.regiments.values() + s.foes.values():
		assert_gte(int(entry.get("supplies", 0)), 0, "live supplies never become negative")
	gut.p("P21 crew control: " + JSON.stringify({"legacy": legacy, "actual": census,
		"actual_days": fell_after, "actual_trace": _of(run.events, "siege_day"), "actual_fall": _of(run.events, "siege_fallen")}))
	assert_eq(String(s.ai_hosts[main]["mode"]), "HOLD")
	assert_false(EnemyTargets.target_held(repo, s, "town", town), "the town is occupied")
	var cell := EnemyTargets.target_cell(repo, s, "town", town)
	var mlog: Array = s.manor_log.filter(func(l: Dictionary) -> bool: return int(l["cell"]) == cell)
	assert_eq(mlog.size(), 1, "its manor moved once, with its reason")
	if mlog.size() == 1:
		assert_true(Words.text(repo, s, mlog[0]["reason"]).contains("siege of"), Words.text(repo, s, mlog[0]["reason"]))
	assert_eq(s.territory_log.size(), 0, "no border moved")
	var letters: Array = s.missives.filter(func(m: Dictionary) -> bool: return String(m["kind"]) == "battle")
	var said := false
	for m: Dictionary in letters:
		for f: Dictionary in m["facts"]:
			said = said or String(f.get("key", "")).begins_with("siege_fallen")
	assert_true(said, "the fall is in a battle letter")
	gut.p("weak garrison: siege from day %d, fell day %d (%d days), assaults %d" % [int(run["begun"]),
		int(run["fell"]), fell_after, _of(run["events"], "siege_repulsed").size()])


func test_a_strongly_held_walled_town_outlasts_the_besiegers_supplies() -> void:
	# Isolate the food horizon; combat collapse and physical routs have separate duration fixtures.
	for stance: Dictionary in repo.battle_stances.values():
		stance["retreat_odds_permille"] = 0
	for outcome: Dictionary in repo.battle_outcomes:
		outcome["rout"] = "none"
		for key: String in ["attacker_loss_permille", "defender_loss_permille", "attacker_morale", "defender_morale"]:
			outcome[key] = 0
	var engine := TickEngine.new(repo)
	repo.balance["ai_think_days"] = 999.0
	# the main host's town, given walls and a citadel before the campaign starts
	var probe_engine := TickEngine.new(repo)
	var probe := _opened(probe_engine)
	while probe.absolute_day() <= _first_appear():
		_day(probe_engine, probe)
	var town := String(probe.ai_hosts[_host("main")]["target_id"])
	repo.burgs[town]["features"] = "walls|citadel"
	ArmyTerrain.forget_grids()
	var r := _invaded(engine, 3, false)
	var s: GameState = r[0]
	assert_eq(String(r[1]), town, "the same town")
	# as played: the town's own stores are empty (only the depot has stock)
	assert_eq(TownStores.stock_of(s, town), {"crown": 0, "lord": 0, "house": 0}, "the town holds no stores")
	var run := _siege_run(engine, s, 40)
	var main := _host("main")
	assert_gt(int(run["begun"]), 0, "the host sat down before the town")
	assert_eq(int(run["fell"]), -1, "the town does not fall")
	assert_gt(int(run["lifted"]), 0, "the siege is lifted")
	assert_true(String(s.ai_hosts[main]["mode"]) in ["RETREAT", "WITHDRAW"], "the host goes home")
	# the hosts before the town fight side by side, so the first that goes home hungry takes the others along
	assert_true(String(run["first_homeward"]).begins_with("supplies for "),
		"the decision to withdraw is caused by exhausted supplies: " + str(run["first_homeward"]))
	assert_true(EnemyTargets.target_held(repo, s, "town", town), "the town is still the crown's")
	assert_true(s.manor_log.filter(func(e: Dictionary) -> bool:
		return Words.text(repo, s, e["reason"]).contains("siege of " + String(repo.burgs[town]["label"]))).is_empty(), "this siege took no manor")
	var best := 0
	var hungry := 0
	for e: Dictionary in run["events"]:
		if String(e.get("kind", "")) == "siege_day":
			best = maxi(best, int(e["progress"]))
			hungry += 1 if bool(e["starving"]) else 0
	assert_eq(hungry, 0, "the garrison does not starve during the siege")
	gut.p("strong walled town, unstocked: siege from day %d, lifted day %d, best progress %d, starving days %d, checked assault rounds %d" % [
		int(run["begun"]), int(run["lifted"]), best, hungry, _of(run["events"], "siege_repulsed").size()])


func test_siege_is_deterministic() -> void:
	var a_engine := TickEngine.new(repo)
	var r := _invaded(a_engine, 1, true)
	var a: GameState = r[0]
	var b := GameState.from_dict(a.to_dict())
	var b_engine := TickEngine.new(repo)
	for n in 14:
		_day(a_engine, a)
	# into the siege, then saved
	var main := _host("main")
	var played := 0
	while String(b.ai_hosts[main]["mode"]) != "SIEGE" and played < 14:
		_day(b_engine, b)
		played += 1
	_day(b_engine, b)
	played += 1
	assert_eq(String(b.ai_hosts[main]["mode"]), "SIEGE", "saved mid-siege")
	assert_gt(int(SiegeSystem.record_of(b, main).get("progress", 0)), 0, "with progress made")
	var mid := b.to_dict()
	var path := RunDir.dir("siege").path_join("mid_siege.json")
	SaveLoad.save_game(b, path)
	var c := SaveLoad.load_game(path)
	var c_engine := TickEngine.new(repo)
	for n in 14 - played:
		_day(c_engine, c)
	var d := GameState.from_dict(mid)
	var d_engine := TickEngine.new(repo)
	for n in 14 - played:
		_day(d_engine, d)
	assert_eq(SaveLoad.state_hash(d), SaveLoad.state_hash(a), "same save, same days, same state")
	assert_eq(SaveLoad.state_hash(c), SaveLoad.state_hash(a), "a save mid-siege plays on the same")
	var floats: Array = []
	_floats_in(a.ai_hosts, "ai_hosts", floats)
	assert_eq(floats, [], "no float in the minds")


func _floats_in(v: Variant, path: String, out: Array) -> void:
	Play.floats_in(v, path, out)


func test_siege_draws_no_random_number() -> void:
	var main := _host("main")
	var s := SuiteData.campaign(repo, 7)
	var g := String(_town_and_garrison(s)[1])
	var town := _besiege(s, main, [g])
	var before: Dictionary = s.rng.to_dict()
	for n in 3:
		SiegeSystem.settle_day(repo, s, [])
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	SiegeSystem.settle_day(repo, s, [])
	assert_eq(s.rng.to_dict(), before, "GameState.rng untouched")
	assert_eq(String(s.ai_hosts[main]["target_id"]), town)

func test_capturing_one_town_does_not_take_a_nearby_towns_manor() -> void:
	var s := SuiteData.campaign(repo, 7)
	var towns := TownStores.realm_towns(repo, s)
	towns.sort()
	var pair: Array[String] = []
	var radius := int(repo.bal("siege_capture_radius_km") * 1000)
	for a: String in towns:
		for b: String in towns:
			if a >= b or repo.burgs[a]["province_code"] != repo.burgs[b]["province_code"]:
				continue
			if _town_m(a).distance_to(_town_m(b)) <= radius and EnemyTargets.target_cell(repo, s, "town", a) != EnemyTargets.target_cell(repo, s, "town", b):
				pair = [a, b]
				break
		if not pair.is_empty():
			break
	assert_eq(pair.size(), 2, "the fixture derives two separate nearby town manors")
	if pair.size() != 2:
		return
	var town := pair[0]
	var protected_town := pair[1]
	var own := EnemyTargets.target_cell(repo, s, "town", town)
	var other := EnemyTargets.target_cell(repo, s, "town", protected_town)
	var old_owner := MapManors.owner_of(repo, s, other)
	var main := _host("main")
	var mind: Dictionary = s.ai_hosts[main]
	mind["mode"] = "SIEGE"
	mind["target_kind"] = "town"
	mind["target_id"] = town
	SiegeRecord.ensure_for(repo, s, main)["progress"] = 1000
	for code: String in EnemyAi.live_regiments(repo, s, main):
		Play.place(repo, s, code, _town_m(town), ArmySystem.ORDER_GARRISON)
	EnemyHostMarch.ensure_deployments(repo, s)
	var guards := _mine()
	Play.arrive(repo, s, guards[0], _town_m(town))
	Play.arrive(repo, s, guards[1], _town_m(protected_town))
	assert_true(SiegeSystem.taken_cells(repo, s, town).has(own))
	assert_false(SiegeSystem.taken_cells(repo, s, town).has(other))
	assert_false(SiegeSystem.capture(repo, s, main).is_empty())
	assert_eq(MapManors.owner_of(repo, s, other), old_owner)
	assert_true(EnemyTargets.target_held(repo, s, "town", protected_town))
	assert_true(s.manor_log.filter(func(e: Dictionary) -> bool: return int(e["cell"]) == other).is_empty())

## The English table's letter.battle.* lines: {key without the prefix: text}.
static func _battle_lines() -> Dictionary:
	var table: Translation = load("res://locale/en.po")
	var out := {}
	for k: StringName in table.get_message_list():
		if String(k).begins_with("letter.battle."):
			out[String(k).trim_prefix("letter.battle.")] = String(table.get_message(k))
	return out


## A unit that fled a battle enters none for battle_disengage_days, a storm no more than any other.
func test_a_storm_waits_for_those_let_go() -> void:
	for fled: String in ["columns", "guard"]:
		var s := SuiteData.campaign(repo, 7)
		var main := _host("main")
		var g := String(_town_and_garrison(s)[1])
		var town := _besiege(s, main, [g])
		_stocked(s, town)
		s.regiments[g]["stance"] = "hold"
		SiegeRecord.ensure_for(repo, s, main)["assault"] = 1
		for code: String in (EnemyAi.regiments_of(s, main) if fled == "columns" else [g]):
			BattleBreak.let_go(repo, s, code, [])
		for n: int in int(repo.bal("battle_disengage_days")) + 1:
			assert_eq(_of(BattleSystem.settle_day(repo, s), "start"), [], fled)
			s.day += 1
		assert_eq(_of(BattleSystem.settle_day(repo, s), "start").size(), 1, "then it is stormed")
