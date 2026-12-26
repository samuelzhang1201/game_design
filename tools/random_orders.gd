extends RefCounted
## Random orders for tools/random_reign.gd: for each action code, parameters that the kernel has some
## chance to accept. An action with no entry in `params_of` is tried with none, and the run's report
## names what was never accepted: a new action shows there until it has its own line here.

## Orders that lead to battles, prisoners and sales, given more often than the rest.
const OFTEN: Array[String] = ["ARMY_MARCH", "ARMY_MARCH", "ARMY_MARCH", "ARMY_TASK", "BATTLE_TASK", "BATTLE_ORDER",
	"HOUSE_SUMMON", "KING_MOVE", "ARMY_RECRUIT", "PRISONER_PROPOSE", "PRISONER_RESPOND", "PRISONER_SETTLE",
	"MANOR_BUY", "MANOR_SELL", "WORKSHOP_RATE", "GOODS_BUY"]
const OFTEN_SHARE := 0.6
## How many times an order the kernel refuses is thrown again before it is given all the same.
const THROWS := 25

var rng := RandomNumberGenerator.new()
var repo: DataRepository
var realm: String
var crown_manors: Array = []  ## the crown's own, by cell (look_round)
var towns: Array = []  ## the crown's own, by burg code (look_round)
var __orders := 0


func _init(p_repo: DataRepository, seed_value: int) -> void:
	repo = p_repo
	realm = repo.resolve_realm("player_realm")
	rng.seed = seed_value


func of(list: Array, none: Variant = "") -> Variant:
	return list[rng.randi() % list.size()] if not list.is_empty() else none


func chance(share: float) -> bool:
	return rng.randf() < share


## What the crown holds now; a walk over the whole map, so not for each order.
func look_round(state: GameState) -> void:
	crown_manors = repo.cells.keys().filter(func(c: int) -> bool:
		return MapManors.is_manor(repo, c) and MapManors.is_crowns(repo, state, c))
	towns = repo.burgs.keys().filter(func(t: String) -> bool:
		return MapOwnership.owner_of(repo, state, repo.burgs[t].province_code) == realm \
			and ArmySeats.holds(repo, state, realm, t))


## An order, mostly one `actions` accepts in `state`.
func order(state: GameState, actions: ActionSystem) -> ActionRequest:
	var code: String = of(OFTEN) if chance(OFTEN_SHARE) else of(repo.actions.keys())
	var out: ActionRequest = null
	for i in THROWS:
		var target: String = of(state.characters.keys()) if repo.actions[code].on_character else ""
		out = ActionRequest.make(code, params_of(code, state), target)
		if chance(0.1) or Msg.is_ok(actions.validate(out, state)):  # some that are refused, too
			break
	return out


func params_of(code: String, state: GameState) -> Dictionary:
	__orders += 1
	var id := "random-%d" % __orders
	var unit := __unit(state)
	var battle := __battle_of(state, unit)
	var at := __place(state)
	var pack := MapCoords.metres_to_pack(repo, at)
	var cell: int = of(crown_manors if chance(0.7) and not crown_manors.is_empty() else repo.cells.keys())
	match code:
		"KING_MOVE":
			if chance(0.5) and battle >= 0: at = Units.at_m(repo, state, unit)
			return {"x_m": at.x, "y_m": at.y}
		"KING_FOLLOW", "SUPPLY_POINT_CLEAR": return {"regiment": unit}
		"KING_SAFE_DEPARTURE":
			var beside := state.battles.filter(func(b: Battle) -> bool: return KingSystem.present(repo, state, b.id))
			var near: Battle = of(beside, null)
			return {"battle_id": near.id if near != null else battle}
		"ARMY_MARCH":
			var seen := Sight.seen_foes(repo, state)
			if not seen.is_empty() and chance(0.5): return {"regiment": unit, "foe": of(seen)}
			var ways: Array = [MapCoords.metres_to_pack(repo, __place(state))] if chance(0.3) else []
			return {"regiment": unit, "x": pack.x, "y": pack.y, "waypoints": ways}
		"ARMY_GARRISON", "ARMY_SEAT": return {"regiment": unit, "town": of(repo.burgs.keys())}
		"ARMY_STANCE":
			var stance := {"regiment": unit, "stance": of(repo.battle_stances.keys())}
			if chance(0.5): stance["facing"] = rng.randi_range(0, 359)
			return stance
		"ARMY_TASK":
			var task := {"request_id": id, "unit_codes": [unit], "kind": of(repo.task_kinds.keys()), "center_x_m": at.x,
				"center_y_m": at.y, "radius_m": rng.randi_range(1000, int(repo.bal("task_max_radius_m")))}
			if chance(0.5): task["unit_codes"].append(__unit(state))
			if chance(0.5): task["known_target_id"] = of(state.foes.keys() + repo.burgs.keys())
			if task["kind"] == "siege" and chance(0.8):   # few of all the towns can be besieged
				task["known_target_id"] = of(repo.burgs.keys().filter(func(t: String) -> bool: return ArmySieges.can_besiege(repo, state, realm, t)))
			return task
		"ARMY_TASK_CANCEL": return {"request_id": id, "task_id": of(state.army_tasks.keys())}
		"SIEGE_PLAN", "SIEGE_ASSAULT":
			var sieges := state.sieges.values().map(func(rec: Siege) -> String: return rec.town)
			return {"town": of(sieges + repo.burgs.keys() if sieges.is_empty() else sieges),
				"alloc": {of(AiDoctrine.SIEGE_TACTICS): rng.randi_range(0, 2000), "blockade": rng.randi_range(0, 2000)}}
		"ARMY_RECRUIT": return __recruits(state, id, unit)
		"BATTLE_ORDER":
			return {"request_id": id, "regiment": unit, "battle_id": battle, "kind": of(["attack", "hold", "retreat", "surrender", "charge", "pursue"])}
		"BATTLE_TASK":
			var fight := {"request_id": id, "regiment": unit, "battle_id": battle, "target_unit": of(state.foes.keys()) if chance(0.7) else "",
				"task": of(["attack", "charge", "hold", "retreat", "pursue", "flank", "hunt_commander", "screen", "guard"])}
			if fight["task"] == "pursue": fight["max_route_m"] = rng.randi_range(500, 20000)
			return fight
		"BATTLE_TASK_CANCEL": return {"request_id": id, "regiment": unit, "battle_id": battle}
		"SUPPLY_POINT_SET":
			var open := SupplyLines.mark_ahead(repo, state, unit, SupplyLines.eligibility(repo, state, unit))
			return {"regiment": unit, "rate": of(Array(SupplyLines.RATES)),
				"town": of(open.keys().filter(func(t: String) -> bool: return Msg.is_ok(open[t])))}
		"SUPPLY_CARRY_SET": return {"regiment": unit, "days": (of(repo.army_carry_loads) as CarryLoad).days}
		"SPY_SEND": return {"x": pack.x, "y": pack.y}
		"PRISONER_PROPOSE": return __proposal(state, id)
		"PRISONER_RESPOND": return {"proposal_id": of(state.prisoner_proposals.keys()), "accepted": chance(0.7)}
		"PRISONER_SETTLE": return {"proposal_id": of(state.prisoner_proposals.keys())}
		"LAW_SET":
			var law: String = of(repo.laws.keys())
			var rule := repo.laws[law]
			return {"law": law, "value": str(rng.randi_range(rule.lowest, rule.highest) if rule.is_range() else of(rule.options))}
		"GOVERNOR_SET", "LEDGER_AUDIT": return {"flow": of(repo.ledger_governance.keys()), "character": of(state.council.values())}
		"TRADE_ROUTE_SET": return {"kingdom": of(repo.kingdoms.keys()), "open": rng.randi() % 2}
		"REALM_GIFT": return {"kingdom": of(repo.kingdoms.keys()), "gold": rng.randi_range(10, 500)}
		"TRIBUTE_SET": return {"kingdom": of(repo.kingdoms.keys()), "gold": rng.randi_range(0, 200), "months": rng.randi_range(1, 12)}
		"LOAN_BORROW":
			return {"lender": of(["guild", "church", "char_guildmaster_tessa"] + state.houses.keys()), "gold": rng.randi_range(1, 200),
				"security": {"manor": cell} if chance(0.7) else {"tariff": of(repo.burgs.keys())}}
		"LOAN_REPAY": return {"loan": of(state.loans.map(func(l: CrownLoan) -> int: return l.id), 0)}
		"AID_ASK": return {"occasion": of(["knight", "ransom", "marriage", "other"])}
		"GOODS_BUY": return {"pool": of(["strategic", "civil"]), "gold": rng.randi_range(10, 400)}
		"GOODS_SELL": return {"pool": of(["strategic", "civil"]), "gold": rng.randi_range(10, 400), "from": of(["crown", "lord"])}
		"ROYAL_RELIEF": return {}
		"TOWN_WALL": return {"town": of(towns)}
		"TREASURY_GIFT": return {"gold": rng.randi_range(10, 1000)}
		"GOODS_GIVE": return {"gold": rng.randi_range(10, 1000), "to": of(["people", "town"]), "town": of(towns)}
		"DUES_PRESS", "DUES_FORGIVE", "HOUSE_SUMMON", "HOUSE_SEND_HOME": return {"house": of(state.houses.keys())}
		"HOUSE_COUNTER":
			return {"house": of(state.houses.keys()), "offer": of(["gold", "manor", "forgive"]), "gold": rng.randi_range(10, 500), "manor": cell}
		"COUNCIL_DEBATE_RULE":
			return {"side": of([state.debate.favours, state.debate.opposes, CouncilDebates.NEITHER])} if state.debate != null else {}
		"FACTION_NEGOTIATE": return {"faction": of(state.factions.keys()), "terms": of([FactionOrders.ALL, FactionOrders.PART])}
		"FACTION_SPLIT":
			var party: String = of(state.factions.keys())
			return {"faction": party, "character": of(state.factions[party].member_ids()) if party != "" else ""}
		"RECRUIT_COURTIER":
			var asked: SeatCandidate = of(repo.candidates)
			return {"seat": asked.seat, "candidate": asked.candidate}
		"CHARACTER_PUNISH": return {"mode": of(Punishments.MODES)}
		"MERCENARY_HIRE": return {"company": of(repo.companies.keys())}
		"MERCENARY_DISMISS": return {}
		"BUILD_ECONOMIC": return {"project": of(["granary", "road"]), "province": of(repo.provinces.keys())}
		"WORKSHOP_RATE": return {"cell": cell, "rate": of(WorkshopSystem.rates(repo))}
		"MANOR_FOCUS": return {"cell": cell, "focus": of(repo.manor_focus.keys())}
		"MANOR_BUILD": return {"cell": cell, "building": of(repo.manor_buildings.keys())}
		"MANOR_DEMOLISH":
			var stands: Dictionary = state.manor_buildings
			var built := int(str(of(stands.keys(), cell)))
			return {"cell": built, "building": of(stands.get(str(built), []))}
		"MANOR_RUSH":
			var work: ManorWork = of(state.manor_works, ManorWork.new(int(str(cell))))
			return {"cell": work.cell, "building": work.building, "days": rng.randi_range(1, 20)}
		"MANOR_SELL":
			var bought := crown_manors.filter(func(c: int) -> bool:
				return not MapManors.default_owner(repo, state, c) in ["", MapManors.crown(state)])
			return {"cell": of(bought, cell)}
		"MANOR_BUY", "MANOR_SEIZE": return {"cell": cell}
	return {}


## A crown unit, half the time one in a battle.
func __unit(state: GameState) -> String:
	if chance(0.5) and not state.battles.is_empty():
		var battle: Battle = of(state.battles)
		var fighting: Array = (battle.att.units + battle.def.units).filter(func(c: String) -> bool: return ArmySystem.realm_of(repo, c, state) == realm)
		if not fighting.is_empty():
			return of(fighting)
	return of(state.regiments.keys().filter(func(c: String) -> bool: return ArmySystem.realm_of(repo, c, state) == realm))


func __battle_of(state: GameState, unit: String) -> int:
	for battle: Battle in state.battles:
		if unit in battle.att.units or unit in battle.def.units:
			return battle.id
	return -1


## Whole metres: near a foe, at a town, or somewhere round a unit.
func __place(state: GameState) -> Vector2i:
	if chance(0.5) and not state.foes.is_empty():
		return Units.at_m(repo, state, of(state.foes.keys())) + __off(3000)
	if chance(0.6):
		var town := repo.burgs[of(repo.burgs.keys())]
		return MapCoords.pack_to_metres(repo, town.at)
	return Units.at_m(repo, state, of(state.regiments.keys())) + __off(60000)


func __off(most: int) -> Vector2i:
	return Vector2i(rng.randi_range(-most, most), rng.randi_range(-most, most))


func __recruits(state: GameState, id: String, unit: String) -> Dictionary:
	var town: String = of(towns)
	var free: Array = repo.commissions.keys().filter(func(c: String) -> bool:
		return Msg.is_ok(MilitaryCommanders.candidate_error(repo, state, c)) and state.characters.has(c) and state.characters[c].kingdom == realm)
	if town == "" or free.is_empty():
		return {}
	var who: String = of(free)
	var out := {"request_id": id, "mode": "new", "arm": of(repo.commissions[who].arms), "unit_code": "",
		"commander_id": who, "noble_permille": of([0, 20, 50]), "source_population_field": of(Array(WorldField.PEOPLE)),
		"total": rng.randi_range(1, 12) * 100, "source_province": repo.burgs[town].province_code, "assembly_town": town}
	if chance(0.5):
		out.merge({"mode": "reinforce", "unit_code": unit, "arm": "", "commander_id": UnitRoster.commander_of(state, unit)}, true)
	return out


func __proposal(state: GameState, id: String) -> Dictionary:
	var held := BattlePresentation.custody_observations(repo, state, realm).filter(
		func(b: KingReport.CustodyReading) -> bool: return b.count > 0)
	if held.is_empty():
		return {}
	var first: KingReport.CustodyReading = of(held)
	var kind: String = of(["ransom", "exchange", "release"])
	var given: Array = [__some_of(first)]
	if kind == "exchange":
		var others := held.filter(func(b: KingReport.CustodyReading) -> bool: return b.origin_realm != first.origin_realm)
		if others.is_empty():
			return {}
		given.append(__some_of(of(others)))
	return {"id": id, "kind": kind, "batches": given, "money": rng.randi_range(1, 500) if kind == "ransom" else 0,
		"parties": {"proposer": realm, "payer": first.origin_realm if kind == "ransom" else ""},
		"terms": {"no_fighting_until_day": state.absolute_day() + rng.randi_range(1, 60)} if chance(0.5) else {}, "reason": "random"}


## All of a batch of prisoners or, where none is named, a part of it.
func __some_of(batch: KingReport.CustodyReading) -> Dictionary:
	var all := batch.count
	var named: Array = batch.named.map(func(n: BattleRecord.Named) -> String: return n.id)
	var count := all if chance(0.5) or not named.is_empty() else rng.randi_range(1, all)
	return {"batch_id": batch.id, "count": count, "named_ids": named,
		"wounded_count": maxi(0, count - (all - batch.wounded_count))}
