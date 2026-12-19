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
