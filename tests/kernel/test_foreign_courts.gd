extends GutTest
## ForeignCourts (ECONOMY_SYSTEM.md §7): each foreign realm's standing toward
## the crown, the band it shows, and Intel.stance_of reading it.

const SuiteData := preload("res://tests/suite_data.gd")

var data: DataRepository
var s: GameState
var why := Msg.make("house.reason.undefended")

func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 44)
	ForeignCourts.ensure(data, s)

func _to(kingdom: String, standing: int) -> void:
	ForeignCourts.move(data, s, kingdom, standing - ForeignCourts.standing(s, kingdom), why)

func test_each_realm_seeds_the_middle_of_its_stance() -> void:
	assert_eq(ForeignCourts.standing(s, "corwyn"), 10)
	assert_eq(ForeignCourts.band(s, "corwyn"), "Neutral")
	assert_eq(ForeignCourts.standing(s, "irongate"), -25)
	assert_eq(ForeignCourts.band(s, "irongate"), "Suspicion")
	assert_false(s.realms.has("kelvarn"), "the player's own realm keeps no record")

## What the prologue needs of the pack's opening stances (PROLOGUE_ACTS.md §7.4).
func test_the_north_is_no_ones_vassal_and_the_raider_opens_in_a_band_it_can_fall_from() -> void:
	var north := data.resolve_realm("neighbor_realm")
	for row: Dictionary in data.world_table("political", "diplomacy").values():
		if north in [String(row["kingdom_code"]), String(row["other_code"])]:
			assert_false(String(row["stance"]) in ["Vassal", "Suzerain"],
				"%s>%s is %s" % [row["kingdom_code"], row["other_code"], row["stance"]])
	var opens := ForeignCourts.band(s, data.resolve_realm("raider_realm"))
	assert_ne(opens, "Enemy", "the foray is what makes it one")
	assert_true(data.standing_bands.any(func(b: Dictionary) -> bool: return String(b["band"]) == opens),
		"%s is a band, not a treaty: a treaty never moves" % opens)

func test_the_band_holds_within_the_margin() -> void:
	_to("irongate", -9)
	assert_eq(ForeignCourts.band(s, "irongate"), "Suspicion")
	_to("irongate", -5)
	assert_eq(ForeignCourts.band(s, "irongate"), "Neutral")
	_to("irongate", -12)
	assert_eq(ForeignCourts.band(s, "irongate"), "Neutral")
	_to("irongate", -16)
	assert_eq(ForeignCourts.band(s, "irongate"), "Suspicion")

func test_a_fall_to_minus_100_lands_in_enemy() -> void:
	var applied := ForeignCourts.move(data, s, "corwyn", -110, why)
	assert_eq(applied, -110, "from 10 the whole fall applies, to -100")
	assert_eq(ForeignCourts.standing(s, "corwyn"), -100)
	assert_eq(ForeignCourts.band(s, "corwyn"), "Enemy")

func test_stance_of_reads_the_band() -> void:
	_to("corwyn", -100)
	assert_eq(Intel.stance_of(data, s, "corwyn"), "Enemy")
	assert_eq(Intel.stance_of(data, null, "corwyn"), "Neutral")
	assert_eq(Intel.stance_of(data, s, data.resolve_realm("player_realm")), Intel.OUR_REALM)

func test_every_move_is_logged_with_its_reason() -> void:
	ForeignCourts.move(data, s, "corwyn", 4, why)
	var last: Dictionary = (s.realms["corwyn"]["log"] as Array).back()
	assert_eq(int(last["delta"]), 4)
	assert_eq(last["reason"], why)

func test_a_rise_is_held_while_locked() -> void:
	s.realms["corwyn"]["host_day"] = s.absolute_day()
	assert_true(ForeignCourts.locked(data, s, "corwyn"))
	assert_eq(ForeignCourts.move(data, s, "corwyn", 5, why), 0)
	assert_eq(ForeignCourts.move(data, s, "corwyn", -5, why), -5)
	s.realms["corwyn"]["host_day"] = s.absolute_day() - int(data.bal("standing_lock_days"))
	assert_false(ForeignCourts.locked(data, s, "corwyn"), "no host in the realm and the months have passed")

func test_an_old_save_seeds_the_realms() -> void:
	var d := s.to_dict()
	d.erase("realms")
	var old := GameState.from_dict(d)
	assert_eq(old.realms, {})
	ForeignCourts.ensure(data, old)
	assert_eq(ForeignCourts.standing(old, "corwyn"), 10)

func test_the_realms_read_back_bit_exact() -> void:
	ForeignCourts.move(data, s, "corwyn", -7, why)
	var d := s.to_dict()
	assert_eq(GameState.from_dict(d).to_dict(), d)

func test_a_treaty_band_does_not_move() -> void:
	s.realms["corwyn"]["band"] = "Vassal"
	ForeignCourts.move(data, s, "corwyn", -110, why)
	assert_eq(ForeignCourts.standing(s, "corwyn"), -100)
	assert_eq(ForeignCourts.band(s, "corwyn"), "Vassal")

func test_an_open_route_raises_standing_one_a_month_up_to_25() -> void:
	_to("irongate", 30)
	for i in 20:
		ForeignCourts.settle_month(data, s)
	assert_eq(ForeignCourts.standing(s, "corwyn"), 25)
	ForeignCourts.settle_month(data, s)
	assert_eq(ForeignCourts.standing(s, "corwyn"), 25)
	assert_eq(ForeignCourts.standing(s, "irongate"), 30, "a realm above the cap keeps its standing")

func test_closing_a_route_costs_ten() -> void:
	var out: Dictionary = ActionSystem.new(data).execute(
		ActionRequest.make("TRADE_ROUTE_SET", {"kingdom": "irongate", "open": 0}), s)
	assert_eq(ForeignCourts.standing(s, "irongate"), -35)
	var lines: Array = (out.get("effects", []) as Array).filter(
		func(e: Dictionary) -> bool: return Msg.key_of(e["reason"]) == "realm.reason.route_closed")
	assert_eq(lines.size(), 1, "the order's ledger says it")
	assert_eq(String(lines[0]["metric"]), "standing")
	assert_almost_eq(float(lines[0]["delta"]), -10.0, 0.001)

func test_a_kingdom_without_a_record_does_not_move() -> void:
	assert_eq(ForeignCourts.move(data, s, "kelvarn", 5, why), 0)
	assert_false(s.realms.has("kelvarn"))

func _foe_in(province: String) -> void:
	var prov: Dictionary = data.provinces[province]
	var m := ArmyRoute.pack_to_metres(data, Vector2(float(prov["center_x"]), float(prov["center_y"])))
	var host: Dictionary = data.raid_hosts[0]
	host["appear_day"] = s.absolute_day() - 10
	EnemyAi.spawn(data, s, host)
	for c: String in s.foes:
		s.foes[c]["x_m"] = m.x
		s.foes[c]["y_m"] = m.y

func test_a_host_across_the_border_drops_standing_to_minus_100_and_locks_it() -> void:
	_foe_in(String(MapManors.controlled_provinces(data, s)[0]))
	var kingdom := ArmySystem.realm_of(data, String(s.foes.keys()[0]), s)
	ForeignCourts.step_day(data, s)
	assert_eq(ForeignCourts.standing(s, kingdom), -100)
	assert_eq(ForeignCourts.band(s, kingdom), "Enemy")
	var logged := (s.realms[kingdom]["log"] as Array).size()
	assert_eq(ForeignCourts.move(data, s, kingdom, 20, why), 0)
	assert_eq((s.realms[kingdom]["log"] as Array).size(), logged, "a move that applies nothing logs nothing")
	s.foes.clear()
	s.realms[kingdom]["host_day"] = s.absolute_day() - int(data.bal("standing_lock_days"))
	assert_eq(ForeignCourts.move(data, s, kingdom, 20, why), 20)

func test_the_treasury_moves_a_tenth_toward_six_months() -> void:
	var path := "economy.kingdoms.corwyn.treasury"
	var t := float(WorldLedger.value_of(data, s, path))
	var g := int(data.bal("foreign_treasury_months")) * ForeignCourts.month_income(data, s, "corwyn")
	ForeignCourts.settle_month(data, s)
	assert_almost_eq(float(WorldLedger.value_of(data, s, path)), t + floorf((float(g) - t) / 10.0), 0.001)

func test_a_treasury_above_its_target_steps_down_toward_it() -> void:
	var path := "economy.kingdoms.corwyn.treasury"
	var g := int(data.bal("foreign_treasury_months")) * ForeignCourts.month_income(data, s, "corwyn")
	var t := float(WorldLedger.value_of(data, s, path))
	WorldLedger.apply(data, s, path, float(g) * 2.0 - t + 7.0, why, "test")
	t = float(WorldLedger.value_of(data, s, path))
	ForeignCourts.settle_month(data, s)
	# the step is cut to whole gold toward zero: -(g + 7) / 10, truncated
	assert_almost_eq(float(WorldLedger.value_of(data, s, path)), t + float(int((float(g) - t) / 10.0)), 0.001)
	assert_lt(float(WorldLedger.value_of(data, s, path)), t)

func _route(kingdom: String) -> Dictionary:
	for r: Dictionary in MarketSystem.routes(data, s):
		if String(r["kingdom"]) == kingdom:
			return r
	return {}

func test_tolls_follow_the_band() -> void:
	_to("corwyn", -100)
	assert_eq(int(_route("corwyn")["toll"]), 0, "an Enemy pays no toll")
	_to("corwyn", 70)
	assert_eq(ForeignCourts.band(s, "corwyn"), "Friendly")
	var r := _route("corwyn")
	var eff := int(Governance.factors(data, s, "trade_route")["efficiency"])
	@warning_ignore("integer_division")
	var want := int(r["value"]) * int(data.bal("trade_toll_permille")) * eff * 1200 / 1000000000
	assert_eq(int(r["claimed"]), want)

func test_the_opening_tolls_are_unchanged() -> void:
	var sum := 0
	for r: Dictionary in MarketSystem.routes(data, s):
		sum += int(r["toll"])
	# the opening on beria, seed 44, measured on the code before tolls followed the band
	assert_eq(sum, 240)
