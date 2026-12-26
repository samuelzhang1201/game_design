class_name SiegeTactics
extends RefCounted
## The besiegers' men and their plan. Each day the POOL is the fit men of the
## record's stationed besiegers (SiegeSystem. stationed): no wounded, no
## captives, no guards of prisoners, none fighting a battle elsewhere. The
## record's `alloc` (tactic -> whole men; {} = no plan received) never sums
## above it. An AI commander plans afresh each day from its doctrine
## (ai_doctrines.csv siege_<tactic>_permille); a standing plan (the crown's) is
## cut when the pool shrinks, in CUT_ORDER, each cut a reasoned line in the
## record's `history`. Whole men, fixed orders, no random number.

## Nobody digs a mine yet: the men an enemy's doctrine puts to it do nothing, and the king's order may put none.
const MINE := "mine"
const CUT_ORDER := ["engines", "ladders", "mine", "bombard", "blockade"]


## The men unit `code` gives a siege of `town` today: its fit men less its
## prisoners' guards (PrisonerBurden.guard_count); none while it fights a
## battle that is not at the town.
static func men_of(repo: DataRepository, state: GameState, code: String, town: String) -> int:
	var b := Battle.of(state, code)
	if b != null and b.town != town:
		return 0
	return maxi(0, ArmySystem.fit_count(repo, state, code) - PrisonerBurden.guard_count(repo, state, code))


## Record `id`'s pool today: men_of over its stationed besiegers.
static func pool(repo: DataRepository, state: GameState, id: String) -> int:
	var town: String = state.sieges[id].town
	var total := 0
	for c: String in SiegeGround.stationed(repo, state, id):
		total += men_of(repo, state, c, town)
	return total


## A tactic's name, a message.
static func word(tactic: String) -> Dictionary:
	return Msg.make("siege.tactic." + tactic)


## Why `alloc` is no plan for `men` ("" when it is): a tactic it names is not
## one of AiDoctrine.SIEGE_TACTICS, a figure is not whole and non-negative, or the sum is above
## the pool.
static func refusal(alloc: Dictionary, men: int) -> Variant:
	var sum := 0
	for t: Variant in alloc:
		if not String(t) in AiDoctrine.SIEGE_TACTICS:
			return Msg.make("siege.refused.no_tactic", {"tactic": String(t)})
		var v: Variant = alloc[t]
		if not (v is int or (v is float and v == floorf(v))) or int(v) < 0:
			return Msg.make("siege.refused.not_whole", {"tactic": word(String(t))})
		sum += int(v)
	if sum > men:
		return Msg.make("siege.refused.too_many", {"planned": sum, "men": men})
	return ""


## Every tactic's men in `alloc`, in AiDoctrine.SIEGE_TACTICS order (0 for one it leaves out).
static func whole(alloc: Dictionary) -> Dictionary:
	var out := {}
	for t: String in AiDoctrine.SIEGE_TACTICS:
		out[t] = int(alloc.get(t, 0))
	return out


## The commander receives plan `alloc` for record `id`: {alloc} stored, or
## {error} (refusal) with the plan kept.
static func allocate(repo: DataRepository, state: GameState, id: String, alloc: Dictionary) -> Dictionary:
	if not state.sieges.has(id):
		return {"error": Msg.diag("siege_tactics.no_siege", {"id": id})}
	var why: Variant = refusal(alloc, pool(repo, state, id))
	if not Msg.is_blank(why):
		return {"error": why}
	var rec := Siege.edit_of(state, id)
	rec.set_plan(whole(alloc))
	return {"alloc": rec.alloc.duplicate()}


## Cuts `alloc` (in place) to `men`, the excess taken in CUT_ORDER. One
## {tactic, from, to} a tactic cut; [] when it fits.
static func cut(alloc: Dictionary, men: int) -> Array:
	var over := -maxi(0, men)
	for t: String in AiDoctrine.SIEGE_TACTICS:
		over += int(alloc.get(t, 0))
	var out: Array = []
	for t: String in CUT_ORDER:
		var has := int(alloc.get(t, 0))
		if over <= 0:
			break
		if has <= 0:
			continue
		var take := mini(has, over)
		alloc[t] = has - take
		over -= take
		out.append({"tactic": t, "from": has, "to": has - take})
	return out


## The plan a doctrine row makes of `men`: its siege_<tactic>_permille shares
## (TownStores.apportion, largest remainder), whole men summing to `men`.
static func plan(doctrine: AiDoctrine, men: int) -> Dictionary:
	var weights := {}
	for t: String in AiDoctrine.SIEGE_TACTICS:
		weights[t] = int(doctrine.siege_shares.get(t, 0))
	return whole(TownStores.apportion(maxi(0, men), weights))


## Record `id`'s plan for today (SiegeSystem.siege_day, before the blockade):
## an AI record plans its pool by its leading host's doctrine; a standing plan
## (the crown's) is cut to the pool, each cut a line in `history`
## (a Siege.Line, alloc_cut).
static func day(repo: DataRepository, state: GameState, id: String) -> void:
	var rec: Siege = state.sieges[id]
	var men := pool(repo, state, id)
	if rec.attacker != repo.resolve_realm("player_realm"):
		var lead := SiegeGround.lead_of(repo, state, rec.town)
		Siege.edit_of(state, id).set_plan(plan(HostMind.doctrine_of(repo, state, lead), men))
		return
	if rec.alloc.is_empty():
		return
	var lines: Array[Siege.Line] = []
	for c: Dictionary in cut(rec.alloc, men):
		lines.append(Siege.Line.cut(state.absolute_day(), String(c["tactic"]), int(c["from"]), int(c["to"]),
			Msg.make("siege.history.alloc_cut", {"town": rec.town, "men": men, "tactic": word(String(c["tactic"])),
				"from": int(c["from"]), "to": int(c["to"])})))
	rec = Siege.edit_of(state, id)
	rec.add_lines(lines)


## The men record `id` puts to `tactic` today: its plan's; with no plan
## received, the whole pool blockades.
static func men_for(repo: DataRepository, state: GameState, id: String, tactic: String) -> int:
	var alloc: Dictionary = state.sieges[id].alloc
	if alloc.is_empty():
		return pool(repo, state, id) if tactic == "blockade" else 0
	return int(alloc.get(tactic, 0))


## --- the ladders ----------------------------------------

## Whether the ladders for the works of `rec`'s town are made; an open town needs none.
static func ladders_ready(repo: DataRepository, state: GameState, rec: Siege) -> bool:
	return rec.ladders >= TownMilitia.works_rule(repo, state, rec.town).ladder_man_days


## The days until `men` have made the ladders `rec`'s town still wants; -1 when nobody makes them.
static func ladders_days(repo: DataRepository, state: GameState, rec: Siege, men: int) -> int:
	var left := maxi(TownMilitia.works_rule(repo, state, rec.town).ladder_man_days - rec.ladders, 0)
	return ceili(float(left) / men) if men > 0 else -1


## How far the ladders are, whole per cent; 100 for an open town.
static func ladders_percent(repo: DataRepository, state: GameState, rec: Siege) -> int:
	var work := TownMilitia.works_rule(repo, state, rec.town).ladder_man_days
	@warning_ignore("integer_division")
	return 100 if work <= 0 else mini(rec.ladders * 100 / work, 100)


## The town's walls as they look from outside, a message: none, whole, worn down less or more than half
## of the way to a breach, or breached.
static func walls_word(repo: DataRepository, state: GameState, rec: Siege) -> Dictionary:
	var falls_at := int(repo.bal("siege_breach_integrity"))
	if not TownWalls.is_fortified(repo, state, rec.town):
		return Msg.make("siege.walls.none")
	if rec.breach:
		return Msg.make("siege.walls.breached")
	if rec.integrity >= 1000:
		return Msg.make("siege.walls.whole")
	return Msg.make("siege.walls.worn" if 2 * rec.integrity >= 1000 + falls_at else "siege.walls.crumbling")


## Record `id`'s ladders today (SiegeSystem.siege_day, after the bombardment): each man the plan puts
## to them does a day's work, until there is ladder_man_days (siege_tactics.csv) of it for the town's
## works. The day they are ready is a reasoned `history` line.
static func make_ladders(repo: DataRepository, state: GameState, id: String) -> void:
	var rec: Siege = state.sieges[id]
	var men := men_for(repo, state, id, "ladders")
	if men <= 0 or ladders_ready(repo, state, rec):
		return
	rec = Siege.edit_of(state, id)
	rec.set_ladders(mini(rec.ladders + men, TownMilitia.works_rule(repo, state, rec.town).ladder_man_days))
	if ladders_ready(repo, state, rec):
		rec.add_lines([Siege.Line.of_ladders(state.absolute_day(), "ladders_ready",
			Msg.make("siege.history.ladders_ready", {"town": rec.town}))])


## A storm of record `id`'s town is thrown back: its ladders are lost, with a `history` line. The
## walls, the breach and the engines stay as they are.
static func lose_ladders(state: GameState, id: String) -> void:
	var rec := Siege.edit_of(state, id)
	if rec.ladders <= 0:
		return
	rec.set_ladders(0)
	rec.add_lines([Siege.Line.of_ladders(state.absolute_day(), "ladders_lost",
		Msg.make("siege.history.ladders_lost", {"town": rec.town}))])


## --- bombardment ----------------------------------------

## The guns unit `code` can fire: its `artillery` × fit / personnel capacity,
## whole (guns whose crews still stand).
static func fit_guns(repo: DataRepository, state: GameState, code: String) -> int:
	var reg := Units.row(repo, code, state)
	if reg == null:
		return 0
	var guns := reg.artillery
	var cap := ArmySystem.personnel_capacity(repo, reg)
	if guns <= 0 or cap <= 0:
		return 0
	@warning_ignore("integer_division")
	return guns * mini(cap, ArmySystem.fit_count(repo, state, code)) / cap


## The works after a day: `crewed` engines knock `damage` each off `integrity`
## (never below 0), then the defenders mend `repair` while it stands above 0
## (never above 1000).
static func batter(integrity: int, crewed: int, damage: int, repair: int) -> int:
	var left := maxi(0, integrity - maxi(0, crewed) * maxi(0, damage))
	return mini(1000, left + maxi(0, repair)) if left > 0 else 0


## Record `id`'s engines and bombardment today (SiegeSystem.siege_day, after
## the plan, before the blockade). A town with no works to batter
## (siege_tactics.csv bombard_damage 0) spends nothing. Else: the engines men's
## work builds engines (siege_engine_man_days each, siege_engine_gold paid on
## finishing — the crown's treasury, an AI record's leading host's plunder;
## short of it the work waits at one engine); the bombard men crew the
## stationed fit guns first, then the built engines (siege_engine_crew each);
## the walls take crewed × bombard_damage and the defenders mend
## garrison_fit × siege_repair_per_100_men / 100 (batter); every
## siege_engine_wear_days a built engine fired, one is lost; integrity at
## siege_breach_integrity or below sets breach 1 for good. Each built, worn
## engine and the breach is a reasoned `history` line.
static func bombard(repo: DataRepository, state: GameState, id: String) -> void:
	var rec: Siege = state.sieges[id]
	var town := rec.town
	var damage := TownMilitia.works_rule(repo, state, town).bombard_damage
	if damage <= 0:
		return
	var lines: Array[Siege.Line] = []
	var today := state.absolute_day()
	var need := maxi(1, int(repo.bal("siege_engine_man_days")))
	var built := rec.engines_built
	var work := rec.engine_work + men_for(repo, state, id, "engines")
	while work >= need:
		if not _pay_engine(repo, state, rec):
			work = need
			break
		built += 1
		work -= need
		lines.append(Siege.Line.of_engines(today, "engine_built", built,
			Msg.make("siege.history.engine_built", {"count": built, "town": town})))
	var guns := 0
	for c: String in SiegeGround.stationed(repo, state, id):
		guns += fit_guns(repo, state, c)
	@warning_ignore("integer_division")
	var crewed := mini(guns + built, men_for(repo, state, id, "bombard") / maxi(1, int(repo.bal("siege_engine_crew"))))
	@warning_ignore("integer_division")
	var repair := SiegeSystem.garrison_fit(repo, state, town) * int(repo.bal("siege_repair_per_100_men")) / 100
	var integrity := batter(rec.integrity, crewed, damage, repair)
	var wear := rec.engine_wear
	if crewed > guns and built > 0:
		wear += 1
		if wear >= maxi(1, int(repo.bal("siege_engine_wear_days"))):
			built -= 1
			wear = 0
			lines.append(Siege.Line.of_engines(today, "engine_worn", built,
				Msg.make("siege.history.engine_worn", {"town": town, "left": built})))
	var breached := not rec.breach and integrity <= int(repo.bal("siege_breach_integrity"))
	if breached:
		lines.append(Siege.Line.breached(today, integrity,
			Msg.make("siege.history.breached", {"town": town, "integrity": integrity})))
	rec = Siege.edit_of(state, id)
	rec.bombarded(built, work, wear, integrity, breached)
	rec.add_lines(lines)


## Pays one engine's siege_engine_gold for record `rec`: the crown's from its
## treasury (WorldLedger), an AI record's from its leading host's plunder.
## False, nothing paid, when the chest holds less.
static func _pay_engine(repo: DataRepository, state: GameState, rec: Siege) -> bool:
	var gold := int(repo.bal("siege_engine_gold"))
	if rec.attacker == repo.resolve_realm("player_realm"):
		if float(WorldFigures.value_of(repo, state, "metrics.treasury")) < float(gold):
			return false
		return WorldLedger.apply(repo, state, "metrics.treasury", -float(gold),
			Msg.make("world.reason.siege_engine", {"town": rec.town}), "siege_engine").moved()
	var lead := SiegeGround.lead_of(repo, state, rec.town)
	var mind := HostMind.of(state, lead)
	if mind == null or mind.plunder < gold:
		return false
	HostMind.edit_of(state, lead).add_plunder(-gold)
	return true
