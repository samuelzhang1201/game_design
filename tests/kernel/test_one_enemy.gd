extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
## What the letters say, what the crown sees, what a march halts before and what can be fought is
## one and the same enemy: `GameState.foes`. A regiment of a realm at war with the crown that stands
## at its place comes into it when the crown sees that place (Sight.meet), and goes back once
## it is out of sight and forgotten. A regiment of any other realm is none of these.

const DAYS := 6

var repo: DataRepository
var engine: TickEngine
var s: GameState
var raider := ""
var mine := ""


func before_each() -> void:
	repo = SuiteData.repo()
	engine = TickEngine.new(repo)
	raider = repo.resolve_realm("raider_realm")
	s = Play.opened_summoned(repo, engine, 42)
	mine = _a_regiment(repo.resolve_realm("player_realm"), 500)


## The first land regiment of `realm` in code order with `men` or more that no host has raised.
func _a_regiment(realm: String, men: int) -> String:
	var codes := s.army_roster.keys()
	codes.sort()
	for code: String in codes:
		var row: Unit = s.army_roster[code]
		if row.kingdom_code == realm and not row.is_naval and not s.foes.has(code) \
				and ArmySystem.living_count(repo, s, code) >= men and Regiment.militia_town_of(s, code) == "":
			return code
	return ""


## `mine` stands `metres` east of where `them` stands.
func _stand_beside(them: String, metres: int) -> void:
	Play.place(repo, s, mine, Units.at_m(repo, s, them) + Vector2i(metres, 0), ArmySystem.ORDER_GARRISON)


## `mine` stands 9 km from where `them` stands, within sight and out of contact with every regiment
## of the raider realm.
func _stand_in_sight(them: String) -> void:
	var at := Units.at_m(repo, s, them)
	for way: Vector2i in [Vector2i(9000, 0), Vector2i(-9000, 0), Vector2i(0, 9000), Vector2i(0, -9000)]:
		if s.army_roster.keys().all(func(code: String) -> bool:
				return s.army_roster[code].kingdom_code != raider or not MapCoords.within_m(Units.at_m(repo, s, code), at + way, 6000)):
			Play.place(repo, s, mine, at + way, ArmySystem.ORDER_GARRISON)
			return
	fail_test("no place in sight of %s and out of contact" % them)


func _day() -> void:
	Play.day(engine, s, true)


## What came of `days` days beside `them`: {seen, fought, letters}, whether it was ever so.
func _what_came(them: String, days: int) -> Dictionary:
	var out := {"seen": false, "fought": false, "letters": false}
	var before := s.missives.size()
	for i in days:
		_day()
		out["seen"] = out["seen"] or them in Sight.seen_foes(repo, s)
		out["fought"] = out["fought"] or Battle.of(s, them) != null
	# the king is far away: the letter of the battle rides to him
	out["letters"] = s.missives.slice(before).any(func(letter: Missive) -> bool: return letter.kind in ["contact", "scout", "king_report"]) \
		or s.couriers.any(func(c: Courier) -> bool: return c.is_king_report())
	return out


## --- the table of the issue: one answer a row ------------------------------------

func test_a_regiment_beside_the_enemys_sees_him_fights_him_and_reads_of_him() -> void:
	var them := _a_regiment(raider, 500)
	_stand_beside(them, 1500)
	assert_eq(_what_came(them, DAYS), {"seen": true, "fought": true, "letters": true})


func test_a_regiment_beside_a_realm_at_peace_does_none_of_it() -> void:
	var feuds := RealmFeuds.new(repo)
	var player := repo.resolve_realm("player_realm")
	var tried := 0
	for realm in MapOwnership.realms_in_play(repo, s):
		if realm == player or feuds.at_war(player, realm):
			continue
		var them := _a_regiment(realm, 500)
		if them == "":
			continue
		tried += 1
		_stand_beside(them, 1500)
		assert_eq(_what_came(them, 2), {"seen": false, "fought": false, "letters": false}, realm)
		assert_false(s.foes.has(them), realm)
	assert_gt(tried, 2, "the pack has realms the crown is at peace with")


## --- before the contact ------------------------------------------------------------

func test_he_is_seen_before_he_is_fought() -> void:
	var them := _a_regiment(raider, 500)
	var at := Units.at_m(repo, s, them)
	_stand_in_sight(them)
	_day()
	assert_true(them in Sight.seen_foes(repo, s), "within player_sight_km")
	assert_null(Battle.of(s, them), "and out of contact")
	assert_eq(Units.at_m(repo, s, them), at, "where he stood before he was seen")
	assert_eq(s.foes[them].host, "")
	assert_eq(ArmyAttack.refusal(repo, s, Units.row(repo, mine, s), them), Msg.ok(), "an attack on him can be ordered")


func test_the_one_who_is_out_of_sight_is_no_foe() -> void:
	var them := _a_regiment(raider, 500)
	_stand_beside(them, 40000)
	var near := Sight.View.of(repo, s)
	_day()
	assert_false(near.sees(Units.at_m(repo, s, them)))
	assert_false(s.foes.has(them))


func test_a_column_does_not_walk_past_him() -> void:
	SuiteData.open_country(repo)
	var them := _a_regiment(raider, 500)
	var at := Units.at_m(repo, s, them)
	_stand_beside(them, 30000)
	ArmyRoute.set_march_m(repo, s, mine, at - Vector2i(30000, 0))
	var battle: Battle = null
	for i in 8:
		_day()
		battle = Battle.of(s, mine)
		if battle != null:
			break
	assert_not_null(battle, "it halts before somebody it can see, and fights")
	assert_true(battle.def.units.any(func(code: String) -> bool: return s.foes[code].garrison_of != ""))
	assert_true(mine in battle.att.units, "it came to him")
	assert_gt(Units.at_m(repo, s, mine).x, at.x - 5000, "it is not past him")
	for i in 10:
		_day()
	assert_gt(battle.rounds, 0, "and the two come to blows")


## --- he comes to nobody --------------------------------------------------------------

func test_a_garrison_met_never_marches_on_the_crown() -> void:
	var them := _a_regiment(raider, 500)
	var at := Units.at_m(repo, s, them)
	_stand_in_sight(them)
	for i in 12:
		_day()
		assert_true(s.foes.has(them))
		assert_eq(s.foes[them].order == ArmySystem.ORDER_MARCH, false, "day %d" % i)
	assert_eq(Units.at_m(repo, s, them), at)
	assert_eq(s.battles.size(), 0)


func test_the_crowns_side_is_always_the_one_that_came() -> void:
	var them := _a_regiment(raider, 500)
	_stand_beside(them, 1500)   # it stands: nobody marched today
	Sight.meet(repo, s)
	var battle := BattleContacts.contact_skeleton_candidate(repo, s, mine, them)
	assert_eq(battle.att.units, [mine])
	assert_eq(battle.def.units, [them])


func test_a_reign_nobody_marches_in_meets_nobody() -> void:
	for i in 3:
		_day()
	assert_eq(s.foes.values().filter(func(e: Regiment) -> bool: return e.host == ""), [])


## --- and afterwards --------------------------------------------------------------------

func test_he_goes_back_when_he_is_out_of_sight_and_forgotten() -> void:
	var them := _a_regiment(raider, 500)
	var place := Units.at_m(repo, s, them)
	var home := s.regiments[mine].at()
	_stand_in_sight(them)
	_day()
	var fallen := MilitaryRoster.transfer_units(repo, s, "test:deaths", [MenMove.OfUnit.new(them, "fit", "dead", 10)], "test: ten fall")
	assert_true(fallen.is_ok(), str(fallen.error))
	var men := ArmySystem.living_count(repo, s, them)
	Play.place(repo, s, mine, home, ArmySystem.ORDER_GARRISON)
	_day()
	assert_true(s.foes.has(them), "the crown remembers him: he stays while his ghost does")
	assert_true(s.sightings.has(them))
	for i in int(repo.bal("ghost_keep_days")) + 2:
		_day()
	assert_false(s.foes.has(them), "forgotten, he is at his place as before")
	assert_eq(Units.at_m(repo, s, them), place)
	assert_eq(ArmySystem.living_count(repo, s, them), men, "with his losses")


func test_one_who_holds_prisoners_stays() -> void:
	var them := _a_regiment(raider, 500)
	_stand_in_sight(them)
	Sight.meet(repo, s)
	var batch := PrisonerBatch.new()
	batch.holder_code = them
	batch.disposition = "held"
	batch.commoners = 5
	s.prisoner_batches["t1"] = batch
	TownMilitia.send_back(repo, s)
	assert_true(s.foes.has(them), "his captives need him where they are")
	s.prisoner_batches.clear()
	TownMilitia.send_back(repo, s)
	assert_false(s.foes.has(them))


## --- a siege of his town -----------------------------------------------------------------

func test_a_siege_has_the_same_defenders_whether_he_was_met_or_not() -> void:
	var them := _a_regiment(raider, 500)
	_stand_in_sight(them)
	var asleep := s.copy()
	Sight.meet(repo, s)
	assert_true(s.foes.has(them))
	var town: String = s.foes[them].garrison_of
	assert_ne(town, "", "he is somebody's garrison")
	var defenders: Array = []
	for state: GameState in [asleep, s]:
		var id := SiegeOpening.open(repo, state, town, repo.resolve_realm("player_realm"))
		defenders.append(state.sieges[id].woken)
		assert_eq(state.sieges[id].militia, [], "a garrison raises no militia")
		assert_eq(ArmyGround.defenders_of(repo, state, town), state.sieges[id].woken)
	assert_true(them in defenders[0])
	assert_eq(defenders[0], defenders[1])


## --- a host that musters -----------------------------------------------------------------

func test_a_host_takes_one_who_was_met_but_none_out_of_a_battle() -> void:
	var codes := s.army_roster.keys().filter(func(c: String) -> bool:
		return s.army_roster[c].kingdom_code == raider and not s.army_roster[c].is_naval and not s.foes.has(c))
	codes.sort()
	var host := _host_of([codes[0], codes[1]])
	_stand_in_sight(codes[0])
	Sight.meet(repo, s)
	_stand_beside(codes[1], 1500)
	Sight.meet(repo, s)
	BattleContacts.detect_contacts(repo, s)
	assert_not_null(Battle.of(s, codes[1]))
	EnemyAi.spawn(repo, s, host)
	assert_eq(s.foes[codes[0]].host, host.host_code)
	assert_eq(s.foes[codes[0]].garrison_of, "")
	assert_eq(s.foes[codes[1]].host, "", "he fights on where he is")


func _host_of(codes: Array) -> RaidHost:
	var host := RaidHost.new()
	host.host_code = "h_test"
	host.role = RaidHost.ROLE_RESERVE
	host.start_px = repo.raid_hosts[0].start_px
	host.regiments.assign(codes)
	return host


## --- the save ----------------------------------------------------------------------------

func test_a_save_from_before_opens_and_meets_him_on_its_first_day() -> void:
	var them := _a_regiment(raider, 500)
	_stand_in_sight(them)
	assert_false(s.foes.has(them), "as a save from before has it: beside him, and he is nobody")
	s = GameState.from_dict(JSON.parse_string(JSON.stringify(s.to_dict())))
	_day()
	assert_true(them in Sight.seen_foes(repo, s))
	var again := GameState.from_dict(s.to_dict())
	assert_eq(again.foes[them].to_dict(), s.foes[them].to_dict())
	assert_eq(again.foes[them].garrison_of, s.foes[them].garrison_of)
