extends GutTest
const Personnel := preload("res://tests/kernel/personnel_helpers.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## Hidden strength (spec §5-6): a float round each arm's
## base, power from heads, training, morale and terrain, grades that show only
## words, and a placeholder battle odds.

var repo: DataRepository

func before_all() -> void:
	repo = SuiteData.repo()

func _land_codes() -> Array:
	var out: Array = []
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if String(r.get("is_naval", "0")) != "1":
			out.append(String(r["regiment_code"]))
	out.sort()
	return out

func _naval_codes() -> Array:
	var out: Array = []
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm")):
		if String(r.get("is_naval", "0")) == "1":
			out.append(String(r["regiment_code"]))
	out.sort()
	return out

func test_the_float_is_deterministic_bounded_and_monthly() -> void:
	var spread := int(repo.bal("army_float_permille"))
	var a := ArmyPower.float_factor(repo, "x", "cavalry", 3)
	assert_eq(a, ArmyPower.float_factor(repo, "x", "cavalry", 3))
	var changed := false
	for t in range(4, 12):
		var f := ArmyPower.float_factor(repo, "x", "cavalry", t)
		assert_between(f, 1000 - spread, 1000 + spread)
		changed = changed or f != a
	assert_true(changed, "the value moves month to month")

func test_training_grades_at_their_edges() -> void:
	assert_eq(Words.text(repo, null, ArmySystem.training_grade(repo, 10)), "Militia")
	assert_eq(Words.text(repo, null, ArmySystem.training_grade(repo, 30)), "Militia")
	assert_eq(Words.text(repo, null, ArmySystem.training_grade(repo, 31)), "Recruits")
	assert_eq(Words.text(repo, null, ArmySystem.training_grade(repo, 50)), "Recruits")
	assert_eq(Words.text(repo, null, ArmySystem.training_grade(repo, 51)), "Well drilled")
	assert_eq(Words.text(repo, null, ArmySystem.training_grade(repo, 80)), "Well drilled")
	assert_eq(Words.text(repo, null, ArmySystem.training_grade(repo, 81)), "Elite")

func test_power_follows_training_morale_and_wounds() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code: String = _land_codes()[0]
	var base := ArmyPower.power(repo, s, code, "defend")
	assert_gt(base, 0)
	s.regiments[code]["training"] = 90
	var drilled := ArmyPower.power(repo, s, code, "defend")
	assert_gt(drilled, base)
	# training factor 500+10*10=600 -> 500+10*90=1400; each power is a whole ceiling
	# (~128 -> ~297 here), so one point either way moves the ratio by up to ~0.02
	assert_almost_eq(float(drilled) / float(base), 1400.0 / 600.0, 0.02)
	assert_false(Personnel.move(repo, s, code, "fit", "wounded", ArmySystem.fit_count(repo, s, code)).has("error"))
	assert_eq(ArmyPower.power(repo, s, code, "defend"), 0, "a regiment of wounded has no power")

## Regression (2026-09-17 review): power's n * fit / heads step used
## to truncate to 0 whenever an arm's fit heads were fewer than the
## regiment's total, so a small fleet (few ships against the regiment's
## whole headcount) always read as 0 power no matter its training.
func test_the_smallest_fleet_has_power_and_training_still_raises_it() -> void:
	var s := SuiteData.campaign(repo, 7)
	var codes := _naval_codes()
	assert_gt(codes.size(), 0, "the player has a fleet")
	var smallest: String = codes[0]
	var smallest_heads := ArmySystem.headcount(repo, Units.row(repo, smallest))
	for code: String in codes:
		var heads := ArmySystem.headcount(repo, Units.row(repo, code))
		if heads < smallest_heads:
			smallest = code
			smallest_heads = heads
	var base := ArmyPower.power(repo, s, smallest, "defend")
	assert_gt(base, 0, "even the smallest fleet has power")
	s.regiments[smallest]["training"] = 90
	var drilled := ArmyPower.power(repo, s, smallest, "defend")
	assert_gt(drilled, base, "raising training raises its power")

func test_strength_grades_against_the_mean_of_its_kind() -> void:
	var s := SuiteData.campaign(repo, 7)
	var codes := _land_codes()
	assert_gt(codes.size(), 1, "the player has several land regiments")
	var code: String = codes[0]
	s.regiments[code]["training"] = 100
	s.regiments[code]["morale"] = 100
	assert_eq(ArmySystem.strength_grade(repo, s, code), Msg.make("army.strength.strong"))
	var weak: String = codes[1]
	assert_false(Personnel.move(repo, s, weak, "fit", "wounded", ArmySystem.fit_count(repo, s, weak)).has("error"))
	assert_eq(ArmySystem.strength_grade(repo, s, weak), Msg.make("army.strength.weak"))

func test_a_lone_kind_is_average() -> void:
	# The pack's player realm has more than one fleet, so this test strips
	# every fleet but the first from its campaign's roster, to assert the
	# spec's rule ("a kind with one regiment is Average") for real rather
	# than skipping via pass_test whenever the pack happens to have several.
	var s := SuiteData.campaign(repo, 7)
	var realm := repo.resolve_realm("player_realm")
	var fleets: Array = []
	for r: Dictionary in MapRegiments.regiments_of(repo, realm, s):
		if String(r.get("is_naval", "0")) == "1":
			fleets.append(r)
	assert_gt(fleets.size(), 0, "the player's realm has a fleet")
	for i in range(1, fleets.size()):
		s.army_roster.erase(String(fleets[i]["regiment_code"]))
		s.regiments.erase(String(fleets[i]["regiment_code"]))
	var lone_code: String = String(fleets[0]["regiment_code"])
	# Differ the lone fleet's power from its starting value so the assertion
	# is not trivially satisfied by the untouched default state.
	s.regiments[lone_code]["training"] = 100
	assert_eq(ArmySystem.strength_grade(repo, s, lone_code), Msg.make("army.strength.average"))

func test_battle_odds_placeholder() -> void:
	var s := SuiteData.campaign(repo, 7)
	var codes := _land_codes()
	var odds := ArmyPower.battle_odds(repo, s, codes[0], codes[1])
	assert_between(odds, 0.0, 1.0)
	s.regiments[codes[0]]["training"] = 100
	assert_gt(ArmyPower.battle_odds(repo, s, codes[0], codes[1]), odds, "a better drilled attacker has better odds")

## Power is read where the regiment stands NOW (军事单位的
## 地理位置数据跟随单位移动变动): a column marched behind walls fights with
## them, exactly as a regiment the pack quartered there would.
func test_power_reads_the_ground_the_regiment_stands_on_now() -> void:
	var realm := repo.resolve_realm("player_realm")
	var code: String = _land_codes()[0]
	var reg := Units.row(repo, code)
	var home_works := ArmyTerrain.works_of(repo, reg)
	# a town of the realm with other works than the regiment's quarters
	var target := ""
	var burgs := repo.burgs.keys()
	burgs.sort()
	for b: String in burgs:
		var row: Dictionary = repo.burgs[b]
		if String(row["kingdom_code"]) != realm:
			continue
		var feats := String(row.get("features", "")).split("|")
		var works := "citadel" if "citadel" in feats else ("walls" if "walls" in feats else "town")
		if works != home_works and works != "town":
			target = b
			break
	assert_ne(target, "", "the realm has a walled town")
	var at := Vector2(float(repo.burgs[target]["x"]), float(repo.burgs[target]["y"]))
	var s := SuiteData.campaign(repo, 7)
	var home := ArmyPower.power(repo, s, code, "defend")
	var m := ArmyRoute.pack_to_metres(repo, at)
	var entry: Dictionary = s.regiments[code]
	entry["x_m"] = m.x
	entry["y_m"] = m.y
	entry["dest_x_m"] = m.x
	entry["dest_y_m"] = m.y
	assert_eq(ArmyTerrain.held_town_of(repo, reg, s), target)
	_seat(s, code, target)   # the works are the seat's (spec 2026-10-07-army-split-and-ground §4.1)
	var moved := ArmyPower.power(repo, s, code, "defend")
	# The same unit quartered there by the roster, with the same state.
	var s2 := SuiteData.campaign(repo, 7)
	var row2: Dictionary = s2.army_roster[code]
	row2["x"] = str(at.x)
	row2["y"] = str(at.y)
	(s2.regiments[code] as Dictionary).erase("x_m")
	_seat(s2, code, target)
	assert_eq(moved, ArmyPower.power(repo, s2, code, "defend"))
	assert_ne(moved, home, "other works change its power")

## `code` holds `town`'s seat in `s`, and no other.
func _seat(s: GameState, code: String, town: String) -> void:
	for t: String in s.town_seat.keys():
		if String(s.town_seat[t]) == code:
			s.town_seat.erase(t)
	s.town_seat[town] = code

func test_power_is_power_on_its_own_ground() -> void:
	var s := SuiteData.campaign(repo, 7)
	for code: String in _land_codes():
		var reg := Units.row(repo, code)
		for stance in ["defend", "attack"]:
			assert_eq(ArmyPower.power(repo, s, code, stance),
				ArmyPower.power_on(repo, s, code, stance, ArmyTerrain.terrain_of(repo, reg, s), ArmyTerrain.works_of(repo, reg, s)),
				"%s %s" % [code, stance])

func test_archers_alone_on_hills_by_the_terrain_table() -> void:
	var r := SuiteData.repo()
	var s := SuiteData.campaign(r, 7)
	var code: String = _land_codes()[0]
	var row: Dictionary = s.army_roster[code]
	for arm in ["infantry", "cavalry", "artillery", "fleet"]:
		row[arm] = "0"
	row["archers"] = "800"
	assert_false(Personnel.replace(r, s, code, 800).has("error"))
	var plains_d := ArmyPower.power_on(r, s, code, "defend", "plains", "")
	var plains_a := ArmyPower.power_on(r, s, code, "attack", "plains", "")
	# army_terrain.csv: hills,archers,1150,1050
	assert_almost_eq(float(ArmyPower.power_on(r, s, code, "defend", "hills", "")) / plains_d, 1.15, 0.01)
	assert_almost_eq(float(ArmyPower.power_on(r, s, code, "attack", "hills", "")) / plains_a, 1.05, 0.01)
	# army_town_defence.csv: walls,archers defend 1250, attack untouched
	assert_almost_eq(float(ArmyPower.power_on(r, s, code, "defend", "plains", "walls")) / plains_d, 1.25, 0.01)
	assert_eq(ArmyPower.power_on(r, s, code, "attack", "plains", "walls"), plains_a)


func test_fit_heads_takes_the_dead_and_the_wounded() -> void:
	assert_eq(ArmySystem.fit_heads(1000, {"wounded": 100, "dead": 50}), 850)
	assert_eq(ArmySystem.fit_heads(1000, {"wounded": 100}), 900, "a save from before the dead: none")
	assert_eq(ArmySystem.fit_heads(1000, {"wounded": 700, "dead": 600}), 0, "never below nothing")

func test_fit_permille_and_power_count_the_dead() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code: String = _land_codes()[0]
	# a regiment of exactly 1000 heads, whatever the pack gave it (the
	# campaign's own roster row: the kernel reads the state's)
	var reg := Units.row(repo, code, s)
	for arm: String in repo.world_table("military", "unit_types"):
		reg[arm] = 0
	reg["infantry"] = 1000
	assert_false(Personnel.replace(repo, s, code, 1000).has("error"))
	assert_eq(ArmySystem.personnel_capacity(repo, reg), 1000)
	var other := GameState.from_dict(s.to_dict())
	var dead := GameState.from_dict(s.to_dict())
	assert_false(Personnel.move(repo, s, code, "fit", "wounded", 100).has("error"))
	assert_false(Personnel.move(repo, s, code, "fit", "dead", 50).has("error"))
	assert_eq(ArmySystem.fit_permille(repo, s, code), 850)
	var by_both := ArmyPower.power(repo, s, code, "defend")
	assert_false(Personnel.move(repo, other, code, "fit", "wounded", 150).has("error"))
	assert_eq(ArmyPower.power(repo, other, code, "defend"), by_both)
	assert_false(Personnel.move(repo, dead, code, "fit", "dead", 1000).has("error"))
	assert_eq(ArmyPower.power(repo, dead, code, "defend"), 0, "a regiment of dead has no power")
	assert_eq(ArmySystem.fit_permille(repo, dead, code), 0)

func test_a_fresh_regiment_has_no_dead_and_old_saves_default_to_none() -> void:
	var code: String = _land_codes()[0]
	assert_eq(int(ArmySystem.starting_state(repo, Units.row(repo, code))["dead"]), 0)
	var s := SuiteData.campaign(repo, 7)
	s.regiments[code].erase("dead")
	assert_eq(ArmySystem.fit_permille(repo, s, code), 1000)
	ArmySystem.settle_month(repo, s)   # an old entry settles without a dead field
	assert_eq(ArmySystem.fit_permille(repo, s, code), 1000)

func test_the_dead_never_recover() -> void:
	var s := SuiteData.campaign(repo, 7)
	var code: String = _land_codes()[0]
	assert_false(Personnel.move(repo, s, code, "fit", "wounded", 100).has("error"))
	assert_false(Personnel.move(repo, s, code, "fit", "dead", 50).has("error"))
	ArmySystem.settle_month(repo, s)
	assert_eq(Personnel.count(s, code, "dead"), 50)
	assert_lt(ArmySystem.wounded_count(repo, s, code), 100)


## power_of_arms (spec 2026-10-07-war-room-annotations-and-planning-pieces
## §1.2): a host of given arms with no state — no wounds, the float at 1000.
## By hand from the CSVs: archers' base is the mean of (1200+800)/2,
## (1000+1000)/2, (800+700)/2, (1000+900)/2, (1200+800)/2, (900+800)/2, (1300+900)/2 = 6650/7 = 950; training 10 -> 600,
## morale 75 -> 875; hills archers defend 1150; a citadel archers 1350.
func test_power_of_arms_is_worked_by_hand() -> void:
	var arms := {"archers": 2000}
	# 2000 * 1000 milli-heads * 950 * 600 * 875 / 1000^3 = 997,500 -> ceil to 998
	assert_eq(ArmyPower.power_of_arms(repo, arms, 2000, 10, 75, "defend", "plains", ""), 998)
	# 997,500 * 1150 / 1000 = 1,147,125 -> ceil to 1148
	assert_eq(ArmyPower.power_of_arms(repo, arms, 2000, 10, 75, "defend", "hills", ""), 1148)
	# and behind a citadel's works: the terrain factor is 1150 * 1350 / 1000 = 1552,
	# 997,500 * 1552 / 1000 = 1,548,120 -> 1549
	assert_eq(ArmyPower.power_of_arms(repo, arms, 2000, 10, 75, "defend", "hills", "citadel"), 1549)
	# works never help the attacker: hills archers attack 1050: 1,047,375 -> 1048
	assert_eq(ArmyPower.power_of_arms(repo, arms, 2000, 10, 75, "attack", "hills", "citadel"), 1048)


func test_power_on_is_power_of_arms_with_the_regiments_own_state() -> void:
	# This checks the caller wiring; identity advantages have their own hand cases.
	var noble_power: Variant = repo.noble_quality["noble"]["power_permille"]
	repo.noble_quality["noble"]["power_permille"] = repo.noble_quality["commoner"]["power_permille"]
	var s := SuiteData.campaign(repo, 7)
	for code: String in _land_codes():
		var reg := Units.row(repo, code, s)
		var st: Dictionary = s.regiments[code]
		var fit := ArmySystem.fit_count(repo, s, code)
		assert_eq(ArmyPower.power_on(repo, s, code, "attack", "hills", "walls"),
			ArmyPower.power_of_arms(repo, reg, fit, int(st["training"]), int(st["morale"]), "attack", "hills", "walls", code, s.tick))
	repo.noble_quality["noble"]["power_permille"] = noble_power
