class_name EnemyAnswer
extends RefCounted
## What a raider host does when some of its columns are in a field battle. Once a day its
## commander asks: with the columns that can get here in time, is this a fight I would take
## (engages)? If so he calls them, the nearest first, as many as there is room for. If
## not, he draws off. The host's mode does not change and its work goes on with the rest: at a
## town it besieges or holds the nearest columns stay (keepers).
##
## Nothing of it is saved: who is called is worked out from where everybody stands. No random number.
## A storm of a town, a truce and the way home are not asked about.

## The modes in which a host answers.
const ANSWERING := HostMind.TARGETING + [HostMind.MODE_ASSEMBLE]
const TOWN_MODES := [HostMind.MODE_DEPLOYING, HostMind.MODE_SIEGE, HostMind.MODE_HOLD]


## The day's look at every field battle a host has a column in, before the hosts march: a side that
## would not take the fight is ordered off; one that would attacks again if its commander had only
## held till now. Nobody is ordered off before the envoys have had their day (BattleParley), nor one
## the king struck at once before the first round.
static func look(repo: DataRepository, state: GameState) -> void:
	for battle: Battle in state.battles:
		var side := __side_asking(repo, state, battle)
		if side == "":
			continue
		var takes := takes_fight(repo, state, battle, side)
		if takes and __holds_by_doctrine(battle, side):
			__order(state, battle, side, "attack", "battle.reason.doctrine")
		elif not takes and __talked(repo, state, battle) and not BattleKingsRite.struck(state, battle):
			__order(state, battle, side, "retreat", "battle.reason.host_draws_off")


## Whether the commander of the hosts on `side` takes the fight: the odds of the columns in it
## and of those he could call against the crown's units he sees there. No unit seen is no fight.
## At a town his whole host is before the walls, and he weighs all of it.
static func takes_fight(repo: DataRepository, state: GameState, battle: Battle, side: String) -> bool:
	var host := __hosts(state, battle, side)[0]
	var foes := __seen_foes(repo, state, battle, side, host)
	var columns := ArmySystem.live_regiments(repo, state, host) if battle.town != "" \
		else __standing(repo, state, battle, side) + __callable(repo, state, battle, side, {})
	return not foes.is_empty() and engages(repo, state, host, columns, foes)


## Whether the host takes a fight of `columns` with the player regiments it sees: their
## odds (BattleRounds.odds_permille of their side_power attacking against the others'
## defending, each against the other's height) at least the doctrine's
## engage_odds_permille. Nothing seen is a fight it takes; without a column it
## takes none. takes_fight says which columns and which regiments count.
static func engages(repo: DataRepository, state: GameState, host_code: String, columns: Array, seen_player_codes: Array) -> bool:
	if columns.is_empty():
		return false
	var stance := func(c: String) -> String: return BattleSystem.stance_of(state, c)
	var att := BattleRounds.side_power(repo, state, columns, stance, true, seen_player_codes)
	var def := BattleRounds.side_power(repo, state, seen_player_codes, stance, false, columns)
	return BattleRounds.odds_permille(att, def) >= HostMind.doctrine_of(repo, state, host_code).engage_odds_permille


## The columns of `host` called to a fight today, each with the place it marches for.
static func called(repo: DataRepository, state: GameState, host: String) -> Dictionary[String, Vector2i]:
	var all: Dictionary[String, Vector2i] = {}
	for battle: Battle in state.battles:
		var side := __side_asking(repo, state, battle)
		if side == "" or not takes_fight(repo, state, battle, side):
			continue
		for code: String in __callable(repo, state, battle, side, all):
			all[code] = battle.at()
	var out: Dictionary[String, Vector2i] = {}
	for code in all:
		if state.foes[code].host == host:
			out[code] = all[code]
	return out


## Whether `code` is on its way to a field battle: it marches for the place of one.
static func on_its_way(state: GameState, code: String) -> bool:
	var column: Regiment = state.foes[code]
	return column.order == ArmySystem.ORDER_MARCH and state.battles.any(func(battle: Battle) -> bool:
		return battle.town == "" and battle.at() == Vector2i(column.dest_x_m, column.dest_y_m))


## Those of `columns` that keep `town` while the others are away: the nearest to it (ties in code
## order), at least one and until they are `garrison_permille` of all the host's fit men.
static func keepers(repo: DataRepository, state: GameState, host: String, town: String, columns: Array) -> Array:
	var at := MapManors.target_point_m(repo, HostMind.KIND_TOWN, town)
	var far := {}
	for c: String in columns:
		far[c] = Units.at_m(repo, state, c).distance_squared_to(at)
	var nearest := columns.duplicate()
	nearest.sort_custom(func(a: String, b: String) -> bool: return a < b if far[a] == far[b] else far[a] < far[b])
	var men := 0
	for c: String in ArmySystem.live_regiments(repo, state, host):
		men += MilitaryRoster.fit(state, c)
	var share := HostMind.doctrine_of(repo, state, host).garrison_permille
	var out: Array = []
	var staying := 0
	for c: String in nearest:
		if not out.is_empty() and staying * 1000 >= men * share:
			break
		out.append(c)
		staying += MilitaryRoster.fit(state, c)
	return out


## Whether `host` is beaten by the battle `battle_id` its side lost: its columns that fought there,
## counted as they came, were at least `host_beaten_permille` of its fit men. A smaller loss costs
## it those columns and nothing more. `lost`: the columns to count where the battle kept no entries.
static func beaten_by(repo: DataRepository, state: GameState, host: String, battle_id: int, lost: Array = []) -> bool:
	var came := __men_who_came(state, host, battle_id)
	if came.is_empty():
		for code: String in lost:
			came[code] = MilitaryRoster.fit(state, code)
	var fought := 0
	for code: String in came:
		fought += came[code]
	var others := 0
	for code: String in ArmySystem.live_regiments(repo, state, host):
		if not came.has(code):
			others += MilitaryRoster.fit(state, code)
	return not came.is_empty() and fought * 1000 >= (fought + others) * int(repo.bal("host_beaten_permille"))


## The fit men each column of `host` brought to a battle, under way or over.
static func __men_who_came(state: GameState, host: String, battle_id: int) -> Dictionary[String, int]:
	var battle := Battle.by_id(state, battle_id)
	var record: BattleRecord = state.battle_records.get(str(Battle.canonical(state, battle_id)))
	var entries: Dictionary[String, BattleRecord.PersonnelEntry] = {}
	if battle != null:
		entries = battle.book.personnel_entries
	elif record != null:
		entries = record.entries
	var out: Dictionary[String, int] = {}
	for entry: BattleRecord.PersonnelEntry in entries.values():
		var column: Regiment = state.foes.get(entry.unit_code)
		if column != null and column.host == host:
			out[entry.unit_code] = out.get(entry.unit_code, 0) + int(entry.counts["fit"])
	return out


## The side of `battle` whose commander has a question today, "" for none: a side of hosts at their
## work, in the open, neither side of it beaten or on its way out.
static func __side_asking(repo: DataRepository, state: GameState, battle: Battle) -> String:
	if battle.town != "" or battle.pending_round != null or battle.flight.routed_side != "":
		return ""
	for side: String in Battle.SIDES:
		if __standing(repo, state, battle, side).is_empty():
			return ""
	for side: String in Battle.SIDES:
		var hosts := __hosts(state, battle, side)
		if not hosts.is_empty():
			var at_work := hosts.all(func(host: String) -> bool: return state.ai_hosts.has(host) and HostMind.of(state, host).mode in ANSWERING)
			return side if at_work and not __seen_foes(repo, state, battle, side, hosts[0]).is_empty() else ""
	return ""


## The hosts with a column on `side`, in the order in which the columns came: the first one's
## doctrine decides for them all.
static func __hosts(state: GameState, battle: Battle, side: String) -> Array[String]:
	var out: Array[String] = []
	for code: String in battle.side(side).units:
		var column: Regiment = state.foes.get(code)
		if column != null and column.host != "" and not column.host in out:
			out.append(column.host)
	return out


static func __standing(repo: DataRepository, state: GameState, battle: Battle, side: String) -> Array:
	return (battle.side(side).units as Array).filter(func(code: String) -> bool:
		return BattleEngagement.stands(repo, state, battle, code))


## The crown's units that stand against `side` and that `host` sees.
static func __seen_foes(repo: DataRepository, state: GameState, battle: Battle, side: String, host: String) -> Array:
	var seen := Sight.seen_by_host(repo, state, host)
	return __standing(repo, state, battle, "def" if side == "att" else "att").filter(
		func(code: String) -> bool: return code in seen)


## The columns the side's hosts can bring up, the nearest first (ties in code order), as many as
## there is room for: free, fit to stand, within `host_call_days` of march by road, spared at the
## town, and not `taken` by another fight.
static func __callable(repo: DataRepository, state: GameState, battle: Battle, side: String,
		taken: Dictionary[String, Vector2i]) -> Array:
	var room := int(repo.bal("battle_max_units")) - (battle.side(side).units as Array).filter(
		func(code: String) -> bool: return not BattleEngagement.leaving(state, battle, code)).size()
	if room <= 0:
		return []
	var ranked: Array = []
	for host: String in __hosts(state, battle, side):
		for code: String in __spared(repo, state, host):
			var away := MapCoords.dist2(Units.at_m(repo, state, code), battle.at())
			if not taken.has(code) and __in_time(repo, state, code, battle.at()):
				ranked.append([away, code])
	ranked.sort()
	return ranked.slice(0, room).map(func(row: Array) -> String: return row[1])


## The free columns of `host` that its town does not need.
static func __spared(repo: DataRepository, state: GameState, host: String) -> Array:
	var free := ArmySystem.live_regiments(repo, state, host).filter(func(code: String) -> bool:
		var tie := (state.foes[code] as Regiment).tie
		return Battle.of(state, code) == null and tie.disengaging == 0 and tie.let_go.is_empty() \
			and tie.let_go_until < 0 and Units.can_fight(repo, state, code) and not BattleBreak.worn(repo, state, code))
	var mind := HostMind.of(state, host)
	if mind == null or not mind.mode in TOWN_MODES or mind.target_id == "":
		return free
	var stay := keepers(repo, state, host, mind.target_id, free)
	return free.filter(func(code: String) -> bool: return not code in stay)


## Whether `code` can walk to `place` in `host_call_days`, once it has broken camp.
static func __in_time(repo: DataRepository, state: GameState, code: String, place: Vector2i) -> bool:
	var reach := ArmyRoute.day_step_m(repo, state, code) * int(repo.bal("host_call_days"))
	var here := Units.at_m(repo, state, code)
	return MapCoords.within_m(here, place, reach) \
		and MarchRoute.length_from(here, ArmyRoute.route_m_of(repo, here, [], place)) <= reach


## Whether the envoys have had their day, the one on which the lines stood drawn up; a battle with
## no stand-off has none.
static func __talked(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	if not BattleDeployment.standoff_on(repo, battle) or battle.ground.joined_day >= 0:
		return true
	var day := BattleDeployment.drawn_up_day(repo, battle)
	return day >= 0 and state.absolute_day() > day


## Whether `side` holds because its commander, not the ground or an event, said so.
static func __holds_by_doctrine(battle: Battle, side: String) -> bool:
	var order := battle.side(side).order
	return order != null and order.kind == "hold" and Msg.key_of(order.reason) == "battle.reason.doctrine"


static func __order(state: GameState, battle: Battle, side: String, kind: String, why: String) -> void:
	Battle.edit_of(state, battle.id).side(side).order = Battle.Order.new(kind, Msg.make(why))
