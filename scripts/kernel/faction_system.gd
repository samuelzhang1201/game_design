class_name FactionSystem
extends RefCounted
## The factions at court (COUNCIL_SYSTEM.md, "Factions"; PROLOGUE_ACTS.md §7.3):
## who stands in one, how far each will go for it, and the stage it has reached.
## An event effect founds one (EventEffects `faction_found`); once a month
## settle_month moves its members and its stage. Rows: data/council/factions.csv,
## faction_escalation.csv, faction_leverage.csv, faction_beats.csv. No random number.
##
## Power is kept in hundredths and cohesion per mille, both whole, so a stage is
## never decided by a rounding.

const LEADERS_TIE := 50.0      # a leader stands by himself
const ALL := "all"
const __SETTLED_BY := ["family", "relative", "noble", "council"]   # who may be drawn in


## Founds `faction` at `stage` with its leader and `members` (ids; a leading "?"
## marks one the king does not see), each at `commitment`. False where the
## faction stands already, or its row, stage or leader is unknown.
static func found(repo: DataRepository, state: GameState, faction: String, stage: String,
		commitment: int, members: Array) -> bool:
	if state.factions.has(faction):
		return false
	var row: Dictionary = repo.factions.get(faction, {})
	if row.is_empty() or not repo.faction_stages.has(stage) or not state.characters.has(String(row["leader"])):
		push_error("FactionSystem: no such faction, stage or leader: %s at %s" % [faction, stage])
		return false
	var f := {"stage": stage, "stage_tick": state.tick, "founded_tick": state.tick, "power": 0, "cohesion": 1000,
		"told": "", "heard": {}, "over_tick": -1, "members": {}, "log": []}
	state.factions[faction] = f
	var why := Msg.make("faction.reason.founded")
	__enter(state, f, String(row["leader"]), commitment, false, why)
	for named: String in members:
		var who := named.trim_prefix("?")
		if who != "" and __may_stand(state, who):
			__enter(state, f, who, commitment, named.begins_with("?"), why)
	__weigh(repo, state, faction)
	return true


## Whether `faction` stands: founded and not over.
static func stands(state: GameState, faction: String) -> bool:
	return state.factions.has(faction) and int(state.factions[faction]["over_tick"]) < 0


## `who` stands with `faction` openly, with at least `commitment`. False where the
## faction does not stand or the person is dead or gone from the court.
static func join(repo: DataRepository, state: GameState, faction: String, who: String,
		commitment: int, reason: Variant) -> bool:
	if not stands(state, faction) or who == "" or not __may_stand(state, who):
		return false
	var f: Dictionary = state.factions[faction]
	if (f["members"] as Dictionary).has(who):
		var member: Dictionary = f["members"][who]
		member["hidden"] = false
		var up := maxi(int(member["commitment"]), commitment) - int(member["commitment"])
		member["commitment"] = int(member["commitment"]) + up
		__log(state, f, "commit", who, up, reason)
	else:
		__enter(state, f, who, commitment, false, reason)
	__weigh(repo, state, faction)
	return true


## Moves the commitment of `who` (a member's id, or ALL) by `delta`; the ids moved,
## sorted. Nobody where the faction does not stand.
static func commit(state: GameState, faction: String, who: String, delta: int, reason: Variant) -> Array[String]:
	var moved: Array[String] = []
	if not stands(state, faction):
		return moved
	var f: Dictionary = state.factions[faction]
	for id: String in members_of(f):
		if who != ALL and who != id:
			continue
		var member: Dictionary = f["members"][id]
		member["commitment"] = clampi(int(member["commitment"]) + delta, 0, 100)
		__log(state, f, "commit", id, delta, reason)
		moved.append(id)
	return moved


## `who` leaves `faction` by the story's word, and is not drawn in again; an event may
## still bring him back (`join`). False for its leader and for one who is no member.
static func leave(repo: DataRepository, state: GameState, faction: String, who: String, reason: Variant) -> bool:
	if not stands(state, faction) or who == String(repo.factions[faction]["leader"]) \
			or not (state.factions[faction]["members"] as Dictionary).has(who):
		return false
	var f: Dictionary = state.factions[faction]
	f["members"].erase(who)
	f["left"] = (f.get("left", []) as Array) + [who]
	__log(state, f, "leave", who, 0, reason)
	__weigh(repo, state, faction)
	return true


## The faction is over: nobody stands in it any longer, and no month moves it. False
## where it does not stand.
static func end(repo: DataRepository, state: GameState, faction: String, reason: Variant) -> bool:
	if not stands(state, faction):
		return false
	state.factions[faction]["over_tick"] = state.tick
	__log(state, state.factions[faction], "over", String(repo.factions[faction]["leader"]), 0, reason)
	return true


## The ids of a faction's members, sorted.
static func members_of(f: Dictionary) -> Array:
	var ids: Array = (f["members"] as Dictionary).keys()
	ids.sort()
	return ids


## The month of every faction that stands: a leader who is dead or gone ends it;
## its members' commitment moves, some leave, one may be drawn in; then its stage,
## the letter about it and the beat it brings.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	var ids: Array = state.factions.keys()
	ids.sort()
	for faction: String in ids:
		if not stands(state, faction) or not repo.factions.has(faction):
			continue
		var f: Dictionary = state.factions[faction]
		var leader := String(repo.factions[faction]["leader"])
		if not __may_stand(state, leader):
			end(repo, state, faction, Msg.make("faction.reason.leaderless"))
			continue
		__move_members(repo, state, f, leader)
		__draw_in(repo, state, f, leader)
		__weigh(repo, state, faction)
		__settle_stage(repo, state, faction)
		__tell(repo, state, faction)
		__bring(repo, state, faction)


## What the factions' stages take from the crown's administrative capacity (0 or less).
static func admin_capacity(repo: DataRepository, state: GameState) -> float:
	var taken := 0.0
	for faction: String in state.factions:
		if stands(state, faction):
			taken += float(repo.faction_stages[String(state.factions[faction]["stage"])]["admin_capacity"])
	return taken


## The houses that stand in the crown's way, sorted: family -> the row of the highest
## stage a faction with an open member of theirs stands at, {dues_withheld_permille,
## summons, lays_decrees_aside}, where that stage asks anything of its houses. The
## crown's own house is never one. While the faction's `enforced_by` holds, its houses
## pay their dues and read out the decrees, and are no readier to answer a summons.
static func obstructing(repo: DataRepository, state: GameState) -> Dictionary:
	var out := {}
	for faction: String in state.factions:
		if not stands(state, faction) or not repo.factions.has(faction):
			continue
		var f: Dictionary = state.factions[faction]
		var row: Dictionary = repo.faction_stages[String(f["stage"])]
		var held := int(row["dues_withheld_permille"])
		var aside := String(row["lays_decrees_aside"]) == "yes"
		var summons := int(row["summons"])
		if held == 0 and not aside and summons == 0:
			continue
		if TriggerDsl.evaluate(String(repo.factions[faction]["enforced_by"]), state, repo):
			held = 0
			aside = false
		for who: String in members_of(f):
			var family := (state.characters[who] as Character).family_name
			if family == "" or family == MapManors.crown(state) or bool(f["members"][who]["hidden"]):
				continue
			var worst: Dictionary = out.get(family, {"dues_withheld_permille": 0, "summons": 0, "lays_decrees_aside": false})
			out[family] = {"dues_withheld_permille": maxi(held, int(worst["dues_withheld_permille"])),
				"summons": mini(summons, int(worst["summons"])),
				"lays_decrees_aside": aside or bool(worst["lays_decrees_aside"])}
	out.sort()
	return out


## Whether the house that holds `province` lays the king's decrees aside there.
static func lays_aside(repo: DataRepository, state: GameState, province: String) -> bool:
	return bool((obstructing(repo, state).get(MapManors.controller_of(repo, state, province), {}) as Dictionary).get("lays_decrees_aside", false))


## Whether the event is one a faction brings before the council by itself.
static func is_beat(repo: DataRepository, event_id: String) -> bool:
	return repo.faction_beats.any(func(beat: Dictionary) -> bool:
		return (repo.chapter_branches.get(String(beat["branch"]), []) as Array).any(func(rule: Dictionary) -> bool:
			return String(rule["event_id"]) == event_id))


## How far `who` would go against the king beside `leader`, 0..100: half way for
## one who has no feeling about either, more for a grievance against the king and
## for a tie to the leader. Commitment moves toward it.
static func resolve_of(state: GameState, who: String, leader: String) -> int:
	var tie := LEADERS_TIE if who == leader else float(RelationshipGraph.edge(state, who, leader).get("sentiment", 0.0))
	return clampi(50 + roundi((tie - float((state.characters[who] as Character).opinion)) / 2.0), 0, 100)


## What a person brings to a faction: intrigue, arms and the weight of a title.
static func weight_of(repo: DataRepository, state: GameState, who: String) -> int:
	var c: Character = state.characters[who]
	return int(c.skills.get("sk_intrigue", 0)) + int(c.skills.get("sk_martial", 0)) \
		+ (int(repo.bal("faction_title_" + c.category)) if c.category in __SETTLED_BY else 0)


## What a house brings to a faction: a point for so many living men of its
## regiments. The crown's own house brings none, its men are the king's.
static func men_of(repo: DataRepository, state: GameState, family: String) -> int:
	if family == "" or family == MapManors.crown(state):
		return 0
	var men := 0
	for code: String in HouseLevies.regiments_of(repo, state, family):
		men += ArmySystem.living_count(repo, state, code)
	@warning_ignore("integer_division")  # whole points
	return men / maxi(1, int(repo.bal("faction_men_per_point")))


## A person who is alive and at court.
static func __may_stand(state: GameState, who: String) -> bool:
	return state.characters.has(who) and not Character.LEFT_COURT in (state.characters[who] as Character).flags \
		and not MilitaryRoster.is_dead(state, who)


static func __enter(state: GameState, f: Dictionary, who: String, commitment: int, hidden: bool, reason: Variant) -> void:
	f["members"][who] = {"commitment": clampi(commitment, 0, 100), "hidden": hidden, "joined_tick": state.tick}
	__log(state, f, "join", who, commitment, reason)


static func __log(state: GameState, f: Dictionary, kind: String, who: String, delta: int, reason: Variant) -> void:
	(f["log"] as Array).append({"tick": state.tick, "kind": kind, "who": who, "delta": delta, "reason": reason})


## Each member's commitment one step toward his resolve; one whose commitment is
## spent, or who is dead or gone, leaves.
static func __move_members(repo: DataRepository, state: GameState, f: Dictionary, leader: String) -> void:
	var step := int(repo.bal("faction_commit_step"))
	for who: String in members_of(f):
		var member: Dictionary = f["members"][who]
		if not __may_stand(state, who):
			f["members"].erase(who)
			__log(state, f, "leave", who, 0, Msg.make("faction.reason.gone"))
			continue
		member["commitment"] = int(move_toward(float(member["commitment"]), float(resolve_of(state, who, leader)), float(step)))
		if who != leader and int(member["commitment"]) < int(repo.bal("faction_leave_commitment")):
			f["members"].erase(who)
			__log(state, f, "leave", who, 0, Msg.make("faction.reason.cooled"))


## Draws in the one person of the realm with the most resolve, if it is enough:
## of the king's family, a noble or a minister, who sits at the council or has a
## tie to the leader, not loyal and not without ambition.
static func __draw_in(repo: DataRepository, state: GameState, f: Dictionary, leader: String) -> void:
	var realm := repo.resolve_realm("player_realm")
	var best := ""
	var most := int(repo.bal("faction_join_resolve")) - 1
	var ids: Array = state.characters.keys()
	ids.sort()
	for who: String in ids:
		var c: Character = state.characters[who]
		if (f["members"] as Dictionary).has(who) or who in f.get("left", []) or not c.category in __SETTLED_BY or c.kingdom != realm \
				or int(c.attributes.get("loyalty", 100)) > int(repo.bal("faction_join_max_loyalty")) \
				or int(c.attributes.get("ambition", 0)) < int(repo.bal("faction_join_min_ambition")) \
				or not __may_stand(state, who) \
				or (c.seat == "" and RelationshipGraph.edge(state, who, leader).is_empty()):
			continue
		var resolve := resolve_of(state, who, leader)
		if resolve > most:
			most = resolve
			best = who
	if best != "":
		__enter(state, f, best, int(repo.bal("faction_join_commitment")), false, Msg.make("faction.reason.drawn_in"))


## Reckons the faction's cohesion and power.
static func __weigh(repo: DataRepository, state: GameState, faction: String) -> void:
	var f: Dictionary = state.factions[faction]
	f["cohesion"] = __cohesion(repo, state, members_of(f))
	var sum := 0
	var houses := {}   # family -> the commitment of its most committed member
	for who: String in members_of(f):
		var goes := int(f["members"][who]["commitment"])
		var family := (state.characters[who] as Character).family_name
		sum += weight_of(repo, state, who) * goes
		houses[family] = maxi(int(houses.get(family, 0)), goes)
	for family: String in houses:
		sum += men_of(repo, state, family) * int(houses[family])
	var leverage := 0
	for row: Dictionary in repo.faction_leverage:
		if String(row["faction_id"]) == faction and TriggerDsl.evaluate(String(row["requires"]), state, repo):
			leverage += int(row["power"])
	@warning_ignore("integer_division")  # hundredths of a point
	f["power"] = maxi(0, sum * int(f["cohesion"]) / 1000 + leverage * 100)


## How well the members hold together, per mille: less for each one more, for each
## pair of rivals and for how far apart their ideologies lie.
static func __cohesion(repo: DataRepository, state: GameState, ids: Array) -> int:
	var rivals := 0
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			if float(RelationshipGraph.edge(state, ids[i], ids[j]).get("sentiment", 0.0)) < 0.0 \
					and float(RelationshipGraph.edge(state, ids[j], ids[i]).get("sentiment", 0.0)) < 0.0:
				rivals += 1
	var spread := 0.0
	for axis: String in OpinionDrift.AXES:
		var stands_at := ids.map(func(id: String) -> float: return float((state.characters[id] as Character).ideology.get(axis, 0)))
		spread += (float(stands_at.max()) - float(stands_at.min())) / 200.0 / OpinionDrift.AXES.size()
	var held := 1.0 - repo.bal("faction_cohesion_member") * (ids.size() - 1) \
		- repo.bal("faction_cohesion_rivals") * rivals - repo.bal("faction_cohesion_spread") * spread
	return roundi(maxf(held, repo.bal("faction_cohesion_min")) * 1000.0)


## One stage up once it has stood out the stage's months and has the next one's
## power, never past the faction's cap, nor past a stage whose beat the king has yet
## to hear; one stage down when it has lost the power of its own.
static func __settle_stage(repo: DataRepository, state: GameState, faction: String) -> void:
	var f: Dictionary = state.factions[faction]
	var row: Dictionary = repo.faction_stages[String(f["stage"])]
	var power := int(f["power"])
	var next := String(row["escalates_to"])
	var to := ""
	if power < int(row["min_faction_power"]) * 100:
		to = String(row["deescalates_to"])
	elif repo.faction_stages.has(next) and state.tick - int(f["stage_tick"]) >= int(row["min_ticks_at_stage"]) \
			and int(repo.faction_stages[next]["stage"]) <= int(repo.factions[faction]["stage_cap"]) \
			and power >= int(repo.faction_stages[next]["min_faction_power"]) * 100 \
			and not __waits(repo, state, faction, String(f["stage"])):
		to = next
	if not repo.faction_stages.has(to):
		return
	__log(state, f, "stage", "", int(repo.faction_stages[to]["stage"]) - int(row["stage"]),
		Msg.make("faction.reason.stronger" if to == next else "faction.reason.weaker"))
	f["stage"] = to
	f["stage_tick"] = state.tick


## The letter about a stage the king has not been told of, where it can be seen:
## by anybody, or by a Spymaster; a stage with a secret beat, once the king has heard it.
static func __tell(repo: DataRepository, state: GameState, faction: String) -> void:
	var f: Dictionary = state.factions[faction]
	var row: Dictionary = repo.faction_stages[String(f["stage"])]
	if String(f["told"]) == String(f["stage"]) \
			or (String(row["visible_without_spymaster"]) != "yes" and not state.council.has("spymaster")) \
			or __hidden(repo, state, faction, String(f["stage"])):
		return
	f["told"] = f["stage"]
	MissiveLog.add(repo, state, MissiveWriter.faction_stage(repo, state, faction))


## Whether the faction has a beat at `stage` that the king has yet to hear, one it
## brings itself: a faction that keeps a secret waits for nobody to find it out.
static func __waits(repo: DataRepository, state: GameState, faction: String, stage: String) -> bool:
	return __unheard(repo, state, faction, stage, false)


## Whether the faction keeps a secret at `stage` that nobody has found out.
static func __hidden(repo: DataRepository, state: GameState, faction: String, stage: String) -> bool:
	return __unheard(repo, state, faction, stage, true)


static func __unheard(repo: DataRepository, state: GameState, faction: String, stage: String, secret: bool) -> bool:
	return repo.faction_beats.any(func(beat: Dictionary) -> bool:
		return String(beat["faction_id"]) == faction and String(beat["stage"]) == stage \
			and (String(beat["secret"]) == "yes") == secret \
			and not (state.factions[faction]["heard"] as Dictionary).has(stage))


## Each beat goes before the council once, when the faction first stands at its
## stage or past it and no earlier than the story allows; one a month. A secret one
## is looked for every month the faction stands at that very stage, until its branch
## opens a scene.
static func __bring(repo: DataRepository, state: GameState, faction: String) -> void:
	var f: Dictionary = state.factions[faction]
	var stands_at := int(repo.faction_stages[String(f["stage"])]["stage"])
	for beat: Dictionary in repo.faction_beats:
		var stage := String(beat["stage"])
		if String(beat["faction_id"]) != faction or (f["heard"] as Dictionary).has(stage) \
				or state.tick < int(beat["from_tick"]) or stands_at < int(repo.faction_stages[stage]["stage"]):
			continue
		var secret := String(beat["secret"]) == "yes"
		if secret and stage != String(f["stage"]):
			continue
		if EventEffects.apply("branch:" + String(beat["branch"]), state, repo).is_empty() and secret:
			continue
		f["heard"][stage] = state.tick
		return
