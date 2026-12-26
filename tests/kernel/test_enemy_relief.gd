extends GutTest
const CrownSiege := preload("res://tests/crown_siege.gd")
const Play := preload("res://tests/invasion_play.gd")
## A host relieves a town of its realm that the king besieges (EnemyRelief): when it is worth it, from a
## raid but not from a siege, and by falling on the besiegers.

var siege: CrownSiege
var host := ""


## The king's two regiments besiege the town; the main host stands 30 km from it, raiding.
func before_each() -> void:
	siege = CrownSiege.new()
	siege.besiege([siege.near, siege.far])
	siege.until_open()
	host = Play.host(siege.repo, RaidHost.ROLE_MAIN)
	for row: RaidHost in siege.repo.raid_hosts:
		if row.host_code == host:
			EnemyAi.spawn(siege.repo, siege.state, row)
	var i := 0
	for code: String in HostMind.regiments_of(siege.state, host):
		Play.place(siege.repo, siege.state, code, _town_m() + Vector2i(-30000, 1500 * i), ArmySystem.ORDER_GARRISON)
		i += 1
	var mind := HostMind.edit_of(siege.state, host)
	mind.enter(HostMind.MODE_RAID, false)
	mind.aim(HostMind.KIND_MANOR, "-1")


func _town_m() -> Vector2i:
	return Play.town_m(siege.repo, siege.town)


func _mind() -> HostMind:
	return HostMind.of(siege.state, host)


func test_a_besieged_town_of_its_realm_is_a_target() -> void:
	var reliefs := EnemyTargets.candidates(siege.repo, siege.state, host).filter(func(c: Dictionary) -> bool:
		return c["kind"] == HostMind.KIND_RELIEF)
	assert_eq(reliefs.map(func(c: Dictionary) -> String: return c["id"]), [siege.town])
	assert_gt(int(reliefs[0]["value"]), siege.repo.ai_doctrines[RaidHost.ROLE_MAIN].relief_bonus)
	siege.repo.balance["ai_sight_km"] = 200.0
	var row := EnemyRelief.candidates(siege.repo, siege.state, host, _town_m(), 1000, [siege.near])[0]
	assert_eq(row["defence"], ArmyPower.power(siege.repo, siege.state, siege.near, "defend"), "the besiegers it sees")


func test_a_raiding_host_leaves_its_raid_and_falls_on_the_besiegers() -> void:
	siege.repo.ai_doctrines[RaidHost.ROLE_MAIN].relief_bonus = 100000
	var events := EnemyAi.think(siege.repo, siege.state, host)
	assert_eq(events.map(func(e: Dictionary) -> String: return e["mode"]), [HostMind.MODE_ADVANCE])
	assert_eq([_mind().target_kind, _mind().target_id], [HostMind.KIND_RELIEF, siege.town])
	var first: String = HostMind.regiments_of(siege.state, host)[0]
	assert_eq(siege.state.foes[first].order, ArmySystem.ORDER_MARCH)
	for _i: int in 6:
		if not siege.state.battles.is_empty():
			break
		siege.day()
	assert_eq(siege.state.battles.size(), 1, "it meets them in the field")
	assert_eq(siege.state.battles[0].town, "", "no storm")


func test_a_town_of_another_realm_is_none_of_its_business() -> void:
	Siege.edit_of(siege.state, Siege.of_town(siege.state, siege.town)).defender = "nobody"
	assert_eq(EnemyRelief.besieged(siege.repo, siege.state, host), [])


func test_it_stays_where_the_town_is_not_worth_it() -> void:
	siege.repo.ai_doctrines[RaidHost.ROLE_MAIN].relief_bonus = -100000
	assert_eq(EnemyAi.think(siege.repo, siege.state, host), [])
	assert_eq(_mind().mode, HostMind.MODE_RAID)


func test_a_host_in_a_siege_of_its_own_stays() -> void:
	siege.repo.ai_doctrines[RaidHost.ROLE_MAIN].relief_bonus = 100000
	HostMind.edit_of(siege.state, host).enter(HostMind.MODE_SIEGE, false)
	assert_eq(EnemyAi.think(siege.repo, siege.state, host), [])


func test_it_chooses_again_once_the_siege_is_over() -> void:
	siege.repo.ai_doctrines[RaidHost.ROLE_MAIN].relief_bonus = 100000
	EnemyAi.think(siege.repo, siege.state, host)
	assert_eq(EnemyAi.arrival_mode(siege.repo, siege.state, host), "", "on its way")
	siege.state.sieges.clear()
	assert_eq(EnemyAi.arrival_mode(siege.repo, siege.state, host), EnemyAi.ARRIVAL_LOST)
