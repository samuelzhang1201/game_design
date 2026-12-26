extends GutTest
## The Marshal's word that a wave of the enemy is in the realm (BorderWatch).
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

var repo: DataRepository
var state: GameState


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 7)


## A unit of the host of `role`, in the field at `at_m`.
func _foe(role: String, at_m: Vector2i) -> String:
	var row: RaidHost = repo.raid_hosts.filter(func(h: RaidHost) -> bool: return h.role == role)[0]
	var code: String = ArmySystem.host_units(repo, state, row)[0]
	if not state.foes.has(code):
		state.foes[code] = ArmySystem.starting_state(repo, Units.row(repo, code, state), state)
	var entry := Regiment.edit_of(state, code)
	entry.host = Play.host(repo, role)
	entry.x_m = at_m.x
	entry.y_m = at_m.y
	return code


func _letters() -> Array:
	return Play.letters(state, MissiveLog.BORDER)


func _our_town() -> Vector2i:
	return Play.town_m(repo, TownStores.realm_towns(repo, state)[0])


func test_the_marshal_tells_once_of_a_wave_seen_on_our_land() -> void:
	_foe(RaidHost.ROLE_RAIDER, _our_town())
	BorderWatch.day(repo, state)
	assert_eq(_letters().size(), 1)
	var letter: Missive = _letters()[0]
	assert_eq(letter.column, "truth", "our own men saw them")
	assert_eq(letter.facts[0].label, Msg.person(state.council["marshal"]))
	assert_string_contains(Words.text(repo, state, letter.facts[0].told()), repo.realm_label(repo.resolve_realm("raider_realm")))
	state.day += 1
	BorderWatch.day(repo, state)
	assert_eq(_letters().size(), 1, "once a wave")
	_foe(RaidHost.ROLE_MAIN, _our_town())
	BorderWatch.day(repo, state)
	assert_eq(_letters().size(), 2, "the second wave is news of its own")
	_foe(RaidHost.ROLE_RESERVE, _our_town())
	BorderWatch.day(repo, state)
	assert_eq(_letters().size(), 2, "its reserve is the same wave")


func test_no_word_of_men_nobody_sees_or_beyond_the_border() -> void:
	var home := HostMind.home_m(repo, state, Play.host(repo, RaidHost.ROLE_RAIDER))
	var code := _foe(RaidHost.ROLE_RAIDER, home)
	Regiment.edit_of(state, state.regiments.keys()[0]).x_m = home.x
	Regiment.edit_of(state, state.regiments.keys()[0]).y_m = home.y
	assert_true(code in Sight.seen_foes(repo, state), "ours stand beside them")
	BorderWatch.day(repo, state)
	assert_eq(_letters(), [], "beyond the border")
	repo.balance["player_sight_km"] = 0.1
	for unit: String in state.regiments:
		Regiment.edit_of(state, unit).order = ArmySystem.ORDER_GARRISON
		Regiment.edit_of(state, unit).x_m = home.x
	_foe(RaidHost.ROLE_RAIDER, _our_town() + Vector2i(1000, 0))
	assert_false(code in Sight.seen_foes(repo, state))
	BorderWatch.day(repo, state)
	assert_eq(_letters(), [], "in the realm, and nobody has seen them")


func test_with_no_marshal_it_is_word_from_the_border() -> void:
	state.council.erase("marshal")
	_foe(RaidHost.ROLE_RAIDER, _our_town())
	BorderWatch.day(repo, state)
	assert_eq((_letters()[0] as Missive).facts[0].label, Msg.make("letter.label.border_word"))


func test_no_other_letter_pushes_it_off_the_board() -> void:
	_foe(RaidHost.ROLE_RAIDER, _our_town())
	BorderWatch.day(repo, state)
	for i: int in int(repo.bal("missive_keep_per_column")) + 1:
		MissiveLog.add(repo, state, Missive.new("monthly", "truth", i, MapTarget.point(Vector2.ZERO), "x", [] as Array[Missive.Fact]))
	assert_eq(_letters().size(), 1)
	BorderWatch.day(repo, state)
	assert_eq(_letters().size(), 1)
