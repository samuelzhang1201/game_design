extends SessionTest
const SuiteData := preload("res://tests/suite_data.gd")
## A regiment's march in km a day: each arm its own speed, by a formula that
## weighs the arm, the supplies, the morale and the training.
## Whole numbers throughout: the pace is kept in TENTHS of a km.
##
##   base   = the slowest arm under the banner, data/army/army_speed.csv (km/day)
##   S      = supplies in hand over army_supply_low_days days of use,
##            per mille, capped at 1000
##   M      = morale x 10, T = training x 10 (both 0..100 -> 0..1000)
##   ready  = (Wa*1000 + Ws*S + Wm*M + Wt*T) / (Wa + Ws + Wm + Wt)
##   pace   = base * 10 * ready / 1000   tenths of a km a day

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.flat_ground(SuiteData.repo())
	# Fix the table and weights so the hand sums below hold whatever the
	# design data is tuned to later.
	repo.army_speed = {"infantry": 20, "archers": 22, "cavalry": 40, "artillery": 12, "fleet": 100}
	repo.balance["army_speed_w_arm"] = 40.0
	repo.balance["army_speed_w_supply"] = 25.0
	repo.balance["army_speed_w_morale"] = 20.0
	repo.balance["army_speed_w_training"] = 15.0


func test_every_arm_has_a_pace() -> void:
	var fresh := SuiteData.repo()
	for arm: String in fresh.world_table("military", "unit_types"):
		assert_gt(int(fresh.army_speed.get(arm, 0)), 0, arm + " has a km/day in army_speed.csv")


func test_readiness_is_the_weighted_mean_of_the_four_scores() -> void:
	# (40*1000 + 25*1000 + 20*700 + 15*100) / 100 = (40000+25000+14000+1500)/100 = 805
	assert_eq(ArmySystem.readiness_permille(repo, 1000, 70, 10), 805)
	# All at their best: 1000. All at their worst: only the arm's own weight, 400.
	assert_eq(ArmySystem.readiness_permille(repo, 1000, 100, 100), 1000)
	assert_eq(ArmySystem.readiness_permille(repo, 0, 0, 0), 400)


func test_supplies_score_by_days_in_hand() -> void:
	# 8 units of 100 a month = 2.4 days of the 5-day low mark -> 480; 600 -> capped 1000; none -> 0.
	assert_eq(ArmyStores.supply_score(repo, 8, 100), 480)
	assert_eq(ArmyStores.supply_score(repo, 600, 100), 1000)
	assert_eq(ArmyStores.supply_score(repo, 0, 100), 0)
	assert_eq(ArmyStores.supply_score(repo, 10, 0), 1000, "a banner that eats nothing never runs short")


func test_a_regiment_marches_at_its_slowest_arm() -> void:
	var reg := {"infantry": 100, "cavalry": 50, "artillery": 0, "archers": 0, "fleet": 0}
	assert_eq(ArmyRoute.base_pace_km(repo, reg), 20, "horse waits for the foot")
	reg["artillery"] = 2
	assert_eq(ArmyRoute.base_pace_km(repo, reg), 12, "and everyone waits for the guns")
	assert_eq(ArmyRoute.base_pace_km(repo, {"cavalry": 10}), 40)


func test_the_pace_in_tenths_of_a_km() -> void:
	# infantry 20 km * 10 * 805 / 1000 = 161 tenths = 16.1 km a day
	assert_eq(ArmyRoute.pace_tenths(repo, 20, 1000, 70, 10), 161)
	# cavalry 40 at the worst: 40 * 10 * 400 / 1000 = 160
	assert_eq(ArmyRoute.pace_tenths(repo, 40, 0, 0, 0), 160)


func test_a_real_regiment_of_the_player_has_a_speed() -> void:
	session.run(&"start_campaign", [42])
	var mine := session.kernel.data.resolve_realm("player_realm")
	var reg: Dictionary = MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state)[0]
	var code := String(reg["regiment_code"])
	var km := ArmyRoute.speed_km_per_day(session.kernel.data, session.kernel.state, code)
	assert_gt(km, 0.0)
	var st: Regiment = Units.record_or_start(session.kernel.data, session.kernel.state, code)
	var expect := ArmyRoute.pace_tenths(session.kernel.data, ArmyRoute.base_pace_km(session.kernel.data, reg),
		ArmyStores.supply_score(session.kernel.data, st.supplies, ArmyStores.supply_use(session.kernel.data, reg, session.kernel.state)),
		st.morale, st.training)
	# on the ground it stands on
	var ground := ArmyTerrain.ground_permille(session.kernel.data, reg, ArmyRoute.position_of(session.kernel.data, session.kernel.state, reg))
	var carried := ArmyStores.load_permille(session.kernel.data, ArmyStores.carry_of(session.kernel.data, st))
	assert_almost_eq(km, expect / 10.0 * float(carried) / 1000.0 * float(ground) / 1000.0, 0.0001)


func test_hunger_and_low_morale_slow_the_march() -> void:
	session.run(&"start_campaign", [42])
	var mine := session.kernel.data.resolve_realm("player_realm")
	var code := String(MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state)[0]["regiment_code"])
	session.fixture(func(st: GameState) -> void: ArmySystem.ensure(session.kernel.data, st))
	var before := ArmyRoute.speed_km_per_day(session.kernel.data, session.kernel.state, code)
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, code).supplies = 0)
	session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, code).morale = 10)
	assert_lt(ArmyRoute.speed_km_per_day(session.kernel.data, session.kernel.state, code), before)


## clicking a counter shows the regiment — its state and
## its march, not only its heads.
func test_the_regiments_detail_card_carries_its_march() -> void:
	session.run(&"start_campaign", [42])
	var mine := session.kernel.data.resolve_realm("player_realm")
	var code := String(MapRegiments.regiments_of(session.kernel.data, mine, session.kernel.state)[0]["regiment_code"])
	var card: Dictionary = Words.worded(session.kernel.data, session.kernel.state, MapRegiments.army_card(session.kernel.data, code, session.kernel.state))
	var march: Dictionary = {}
	for s: Dictionary in card["stats"]:
		if String(s["key"]) == "army_march":
			march = s
	assert_false(march.is_empty(), "the card's icons include the march")
	assert_eq(String(march["text"]), "%d km a day" % roundi(ArmyRoute.speed_km_per_day(session.kernel.data, session.kernel.state, code)))
	assert_true(session.kernel.data.resource_icons.has("army_march"), "with its icon row")


## The map's two bars: red the readiness, yellow the supply.
func test_the_bars_are_readiness_and_supply() -> void:
	var st := SuiteData.campaign(repo, 7)
	# the first of the realm's units whose month's use is a multiple of ten,
	# so the hand sums below take a whole number of units a day
	var reg: Dictionary = {}
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), st):
		if ArmyStores.supply_use(repo, r, st) > 0 and ArmyStores.supply_use(repo, r, st) % 10 == 0:
			reg = r
			break
	assert_false(reg.is_empty(), "the realm has a unit whose use is a multiple of ten")
	var code := String(reg["regiment_code"])
	var use := ArmyStores.supply_use(repo, reg, st)
	# three days in hand, a 20-day load: the supply score is 3 of the 5-day low mark = 600
	# (use*3/30 units), readiness
	# (40*1000 + 25*600 + 20*500 + 15*200) / 100 = 680; the yellow bar is
	# three days of the 20 carried (it falls every day) = 150.
	@warning_ignore("integer_division")
	var supplies := use * 3 / 30
	var stands := Regiment.edit_of(st, code)
	stands.morale = 50
	stands.training = 20
	stands.supplies = supplies
	stands.carry_days = 20
	assert_eq(ArmySystem.bars_of(repo, st, code), Vector2i(680, 150))


func test_a_foreign_regiment_reads_as_it_would_start() -> void:
	repo.balance["army_start_morale"] = 70.0
	repo.balance["army_start_training"] = 10.0
	var mine := repo.resolve_realm("player_realm")
	var army := ArmySystem.roster(repo)
	var codes := army.keys()
	codes.sort()
	for c: String in codes:
		var reg: Dictionary = army[c]
		if String(reg["kingdom_code"]) != mine:
			# twenty days of a 20-day load: the supply score full, readiness 805
			# (above); the stores bar a whole unit or two short of 1000, the
			# start being rounded down to whole units
			var bars := ArmySystem.bars_of(repo, null, String(reg["regiment_code"]))
			assert_eq(bars.x, 805)
			assert_between(bars.y, 990, 1000)
			return
	fail_test("the pack has no foreign regiment")
