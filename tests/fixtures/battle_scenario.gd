extends RefCounted
## Every campaign here is Play.land_regiments' own (seed 42), and is asked for before the data
## is changed: SuiteData.campaign then builds one, not one for each.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

static func contact(repo: DataRepository, day: int) -> GameState:
	var s := SuiteData.campaign(repo, 42)
	s.tick = 1
	s.day = day
	var mine: Array = Play.land_regiments(repo, 400)
	var reg := Units.row(repo, String(mine[0]), s)
	var at := MapCoords.pack_to_metres(repo, Vector2(float(reg.x), float(reg.y)))
	Play.park_army(repo, s, at)
	s.ai_hosts.clear()
	s.foes.clear()
	Play.place(repo, s, String(mine[0]), at, ArmySystem.ORDER_STANDBY)
	var foes: Array = []
	for host: RaidHost in repo.raid_hosts:
		foes.append_array(ArmySystem.host_units(repo, s, host))
	foes.sort()
	var code := String(foes[0])
	s.foes[code] = ArmySystem.starting_state(repo, Units.row(repo, code, s))
	Regiment.edit_of(s, code).extra["battle_plan"] = "attack"
	Play.place(repo, s, code, at + Vector2i(1000, 0), ArmySystem.ORDER_STANDBY)
	repo.battle_outcomes = [SuiteData.filled(RoundTier.new(), {"tier": "fixture", "eff_min": 0, "eff_max": 1000,
		"attacker_loss_permille": 100, "defender_loss_permille": 100,
		"wounded_share_permille": 500, "attacker_morale": 0, "defender_morale": 0,
		"rout": "none"})]
	for stance: StanceRule in repo.battle_stances.values():
		stance.retreat_odds_permille = 0
	return s

## `contact` drawn up: the lines formed today, the crown on "def". `second`: a second unit of the crown
## beside the first, under a commander of its own. `{repo, state, battle}`.
static func formed(second := false) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.loaded())
	var s := contact(repo, 10)
	BattleContacts.detect_contacts(repo, s)
	var b: Battle = s.battles[0]
	if second:
		var code := String(Play.land_regiments(repo, 400)[2])
		Play.place(repo, s, code, s.regiments[String(b.def.units[0])].at(), ArmySystem.ORDER_STANDBY)
		b.def.units.append(code)
	for code: String in b.att.units + b.def.units:
		b.ground.formed_day[code] = s.absolute_day()
	return {"repo": repo, "state": s, "battle": b}

static func roundtrip(state: GameState) -> GameState:
	return GameState.from_dict(JSON.parse_string(JSON.stringify(state.to_dict())))

static func two_battles(repo: DataRepository, day: int) -> GameState:
	var s := contact(repo, day)
	var mine: Array = Play.land_regiments(repo, 400)
	var first: Regiment = s.regiments[String(mine[0])]
	var at := Vector2i(first.x_m, first.y_m) + Vector2i(0, 100000)
	Play.place(repo, s, String(mine[1]), at, ArmySystem.ORDER_STANDBY)
	for host: RaidHost in repo.raid_hosts:
		for code: String in ArmySystem.host_units(repo, s, host):
			if not s.foes.has(code):
				s.foes[code] = ArmySystem.starting_state(repo, Units.row(repo, code, s))
				Regiment.edit_of(s, code).extra["battle_plan"] = "attack"
				Play.place(repo, s, code, at + Vector2i(1000, 0), ArmySystem.ORDER_STANDBY)
				return s
	return s

static func moving_contact(repo: DataRepository, day: int) -> GameState:
	var state := SuiteData.campaign(repo, 42)
	var mine: Array = Play.land_regiments(repo, 1)
	state.tick = 1
	state.day = day
	for arm in repo.arm_rules:
		repo.arm_rules[arm].km_per_day = 1
	for ground: String in repo.army_ground_speed:
		repo.army_ground_speed[ground] = 1000
	for key: String in repo.weather_odds:
		repo.weather_odds[key] = {"clear": 1}
	repo.law_effects = repo.law_effects.filter(func(row: LawEffect) -> bool:
		return row.channel != LawEffect.PACE)
	repo.balance["army_clearance_on"] = 0.0
	repo.balance["battle_contact_km"] = 0.0
	state.foes.clear()
	state.ai_hosts.clear()
	var host := repo.raid_hosts[0]
	var enemies: Array = ArmySystem.host_units(repo, state, host)
	var player_code := String(mine[0])
	var foe_code := String(enemies[0])
	var player_reg := Units.row(repo, player_code, state)
	var spot := MapCoords.pack_to_metres(repo, Vector2(float(player_reg.x), float(player_reg.y)))
	Play.park_army(repo, state, spot)
	var contact_point := spot + Vector2i(2000, 0)
	Play.place(repo, state, player_code, spot, ArmySystem.ORDER_MARCH)
	Regiment.edit_of(state, player_code).carry_days = 10
	Regiment.edit_of(state, player_code).morale = 100
	Regiment.edit_of(state, player_code).training = 100
	Regiment.edit_of(state, player_code).supplies = ArmyStores.supply_use(repo,
		Units.row(repo, player_code, state), state) * 6
	Regiment.edit_of(state, player_code).dest_x_m = spot.x + 5000
	Regiment.edit_of(state, player_code).dest_y_m = spot.y
	var foe := ArmySystem.starting_state(repo, Units.row(repo, foe_code, state))
	foe.x_m = contact_point.x
	foe.y_m = contact_point.y
	foe.dest_x_m = contact_point.x - 10000
	foe.dest_y_m = spot.y
	foe.order = ArmySystem.ORDER_MARCH
	foe.carry_days = 10
	foe.extra["battle_plan"] = "attack"
	foe.morale = 100
	foe.training = 100
	foe.supplies = ArmyStores.supply_use(repo, Units.row(repo, foe_code, state), state) * 6
	state.foes[foe_code] = foe
	return state


static func moving_two_battles(repo: DataRepository, day: int) -> GameState:
	var state := moving_contact(repo, day)
	var mine: Array = Play.land_regiments(repo, 1)
	if mine.size() < 2 and not mine.is_empty():
		var source_player := String(mine[0])
		var alias_player := source_player + "_fixture_2"
		var player_row: Unit = state.army_roster[source_player].clone()
		player_row.regiment_code = alias_player
		state.army_roster[alias_player] = player_row
		state.regiments[alias_player] = state.regiments[source_player].clone() as Regiment
		mine.append(alias_player)
	var enemy_codes: Array = []
	for host: RaidHost in repo.raid_hosts:
		enemy_codes.append_array(ArmySystem.host_units(repo, state, host))
	enemy_codes = enemy_codes.filter(func(code: String) -> bool: return not state.foes.has(code))
	enemy_codes.sort()
	if enemy_codes.is_empty():
		var source_foe := String(state.foes.keys()[0])
		var alias_foe := source_foe + "_fixture_2"
		var foe_row: Unit = state.army_roster[source_foe].clone()
		foe_row.regiment_code = alias_foe
		state.army_roster[alias_foe] = foe_row
		enemy_codes.append(alias_foe)
	var second_player := String(mine[1])
	var second_foe := String(enemy_codes[0])
	var first_foe := String(state.foes.keys()[0])
	var origin_reg := Units.row(repo, second_player, state)
	var second_at := MapCoords.pack_to_metres(repo,
		Vector2(float(origin_reg.x), float(origin_reg.y)))
	var first_at := Vector2i(state.regiments[String(mine[0])].x_m,
		state.regiments[String(mine[0])].y_m)
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	if second_at.distance_to(first_at) <= reach * 2:
		second_at = first_at + Vector2i(maxi(reach * 3, 30000), 0)
	Play.place(repo, state, second_player, second_at, ArmySystem.ORDER_MARCH)
	Regiment.edit_of(state, second_player).carry_days = 10
	Regiment.edit_of(state, second_player).morale = 100
	Regiment.edit_of(state, second_player).training = 100
	Regiment.edit_of(state, second_player).supplies = ArmyStores.supply_use(repo,
		Units.row(repo, second_player, state), state) * 6
	Regiment.edit_of(state, second_player).dest_x_m = second_at.x + 600
	var second := ArmySystem.starting_state(repo, Units.row(repo, second_foe, state))
	second.x_m = second_at.x + 600
	second.y_m = second_at.y
	second.dest_x_m = second_at.x
	second.dest_y_m = second_at.y
	second.order = ArmySystem.ORDER_MARCH
	second.carry_days = 10
	second.extra["battle_plan"] = "attack"
	second.morale = 100
	second.training = 100
	second.supplies = ArmyStores.supply_use(repo, Units.row(repo, second_foe, state), state) * 6
	state.foes[second_foe] = second
	return state
