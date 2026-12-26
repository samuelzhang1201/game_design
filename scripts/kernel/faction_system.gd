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
	var rule: FactionRule = repo.factions.get(faction)
	if rule == null or not repo.faction_stages.has(stage) or not state.characters.has(rule.leader):
		push_error("FactionSystem: no such faction, stage or leader: %s at %s" % [faction, stage])
		return false
	var f := Faction.new()
	f.stage = stage
	f.stage_tick = state.tick
	state.factions[faction] = f
	var why := Msg.make("faction.reason.founded")
	__enter(state, f, rule.leader, commitment, false, why)
	for named: String in members:
		var who := named.trim_prefix("?")
		if who != "" and __may_stand(state, who):
			__enter(state, f, who, commitment, named.begins_with("?"), why)
	return true


## Whether `faction` stands: founded and not over.
static func stands(state: GameState, faction: String) -> bool:
	return state.factions.has(faction) and state.factions[faction].stands()


## `who` stands with `faction` openly, with at least `commitment`. False where the
## faction does not stand or the person is dead or gone from the court.
static func join(state: GameState, faction: String, who: String,
		commitment: int, reason: Variant) -> bool:
	if not stands(state, faction) or who == "" or not __may_stand(state, who):
		return false
	var f := state.factions[faction]
	if f.members.has(who):
		f.members[who].hidden = false
		__push(state, f, who, maxi(0, commitment - f.members[who].commitment), reason)
	else:
		__enter(state, f, who, commitment, false, reason)
	f.left.erase(who)
	return true


## Moves the commitment of `who` (a member's id, or ALL) by `delta`, within 0..100;
## id -> what it really moved by, for those it moved, sorted by id. Nobody where the
## faction does not stand.
static func commit(state: GameState, faction: String, who: String, delta: int, reason: Variant) -> Dictionary[String, int]:
	var moved: Dictionary[String, int] = {}
	if not stands(state, faction):
		return moved
	var f := state.factions[faction]
	for id: String in f.member_ids():
		if who == ALL or who == id:
			var by := __push(state, f, id, delta, reason)
			if by != 0:
				moved[id] = by
	return moved


## `who` leaves `faction` by the story's word, and is not drawn in again; an event may
## still bring him back (`join`). False for its leader and for one who is no member.
static func leave(repo: DataRepository, state: GameState, faction: String, who: String, reason: Variant) -> bool:
	if not stands(state, faction) or who == repo.factions[faction].leader \
			or not state.factions[faction].members.has(who):
		return false
	var f := state.factions[faction]
	__go(state, f, who, reason)
	f.left.append(who)
	return true


## The king learns that `who` stands in `faction`, and sees him there from now on. Of a faction
## he was never told of, he is told with it. Nothing for one who does not stand in it.
static func find_out(repo: DataRepository, state: GameState, faction: String, who: String, reason: Variant) -> void:
	if not stands(state, faction) or not state.factions[faction].members.has(who):
		return
	var f := state.factions[faction]
	f.members[who].hidden = false
	__log(state, f, "found", who, 0, reason)
	if f.told == "":
		__tell(repo, state, faction)


## The faction is over: nobody stands in it any longer, and no month moves it. False
## where it does not stand.
static func end(repo: DataRepository, state: GameState, faction: String, reason: Variant) -> bool:
	if not stands(state, faction):
		return false
	state.factions[faction].over_tick = state.tick
	__log(state, state.factions[faction], "over", repo.factions[faction].leader, 0, reason)
	return true


## Moves one member's commitment within 0..100 and logs what it moved by, if anything.
static func __push(state: GameState, f: Faction, who: String, delta: int, reason: Variant) -> int:
	var member := f.members[who]
	var by := clampi(member.commitment + delta, 0, 100) - member.commitment
	member.commitment += by
	if by != 0:
		__log(state, f, "commit", who, by, reason)
	return by


## The month of every faction that stands: a leader who is dead or gone ends it;
## its members' commitment moves, some leave, one may be drawn in; then its stage,
## the letter about it and the beat it brings.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	var ids: Array = state.factions.keys()
	ids.sort()
	for faction: String in ids:
		if not stands(state, faction) or not repo.factions.has(faction):
			continue
		var f := state.factions[faction]
		var leader := repo.factions[faction].leader
		if not __may_stand(state, leader):
			end(repo, state, faction, Msg.make("faction.reason.leaderless"))
			continue
		__move_members(repo, state, f, leader)
		__draw_in(repo, state, f, leader)
		__settle_stage(repo, state, faction)
		__tell(repo, state, faction)
		__bring(repo, state, faction)


## What the factions' stages take from the crown's administrative capacity (0 or less).
static func admin_capacity(repo: DataRepository, state: GameState) -> float:
	var taken := 0.0
	for faction: String in state.factions:
		if stands(state, faction):
			taken += repo.faction_stages[state.factions[faction].stage].admin_capacity
	return taken


## The houses that stand in the crown's way, sorted, and how: by the stage of a faction with
## an open member of theirs, the hardest on each count for a house with members in two. The
## crown's own house is never one. While the faction's `enforced_by` holds, its houses
## pay their dues and read out the decrees, and are no readier to answer a summons.
static func obstructing(repo: DataRepository, state: GameState) -> Dictionary[String, FactionStage.Obstruction]:
	var out: Dictionary[String, FactionStage.Obstruction] = {}
	for faction: String in state.factions:
		if not stands(state, faction) or not repo.factions.has(faction):
			continue
		var f := state.factions[faction]
		var how := repo.faction_stages[f.stage].obstruction
		if how == null:
			continue
		if TriggerDsl.evaluate(repo.factions[faction].enforced_by, state, repo):
			how = how.enforced()
		for who: String in f.member_ids():
			var family := (state.characters[who] as Character).family_name
			if family == "" or family == MapManors.crown(state) or f.members[who].hidden:
				continue
			out[family] = how.harder(out[family]) if out.has(family) else how
	out.sort()
	return out


## How one house stands in the crown's way: nothing asked where it does not.
static func obstruction_of(repo: DataRepository, state: GameState, family: String) -> FactionStage.Obstruction:
	return obstructing(repo, state).get(family, FactionStage.Obstruction.new())


## Whether the house that holds `province` lays the king's decrees aside there.
static func lays_aside(repo: DataRepository, state: GameState, province: String) -> bool:
	return obstruction_of(repo, state, MapManors.controller_of(repo, state, province)).lays_decrees_aside


## Whether `faction` stands in name only: nobody is in it beside its leader, seen or
## unseen, or it has the power for no more than grumbling, the first of the stages.
static func spent(repo: DataRepository, state: GameState, faction: String) -> bool:
	return stands(state, faction) and (state.factions[faction].members.size() == 1 \
		or repo.faction_stages[state.factions[faction].stage].rank == 1)


## Whether the event is one a faction brings before the council by itself.
static func is_beat(repo: DataRepository, event_id: String) -> bool:
	return repo.faction_beats.any(func(beat: FactionBeat) -> bool: return repo.branch_opens(beat.branch, event_id))


## How far `who` would go against the king beside `leader`, 0..100: half way for
## one who has no feeling about either, more for a grievance against the king and
## for a tie to the leader. Commitment moves toward it.
static func resolve_of(state: GameState, who: String, leader: String) -> int:
	var tie := LEADERS_TIE if who == leader else RelationshipGraph.feeling(state, who, leader)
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


## Whether `who` is a person of the state, alive and not gone from the court.
static func at_court(state: GameState, who: String) -> bool:
	return state.characters.has(who) and not Character.LEFT_COURT in (state.characters[who] as Character).flags \
		and not MilitaryRoster.is_dead(state, who)


## Whether `who` may stand with a faction: a person at court, or one who left it to do so.
static func __may_stand(state: GameState, who: String) -> bool:
	return at_court(state, who) or (state.characters.has(who) and not MilitaryRoster.is_dead(state, who)
		and Character.WENT_OVER in (state.characters[who] as Character).flags)


static func __enter(state: GameState, f: Faction, who: String, commitment: int, hidden: bool, reason: Variant) -> void:
	var member := Faction.Member.new()
	member.commitment = clampi(commitment, 0, 100)
	member.hidden = hidden
	member.joined_tick = state.tick
	f.members[who] = member
	__log(state, f, "join", who, member.commitment, reason)


## A member who stands in it no longer. Logged while he still is one, so that the line of
## one the king does not see is marked.
static func __go(state: GameState, f: Faction, who: String, reason: Variant) -> void:
	__log(state, f, "leave", who, 0, reason)
	f.members.erase(who)


static func __log(state: GameState, f: Faction, kind: String, who: String, delta: int, reason: Variant) -> void:
	var line := {"tick": state.tick, "kind": kind, "who": who, "delta": delta, "reason": reason}
	if f.members.has(who) and f.members[who].hidden:
		line["hidden"] = true
	f.history.append(line)


## The lines of the faction's log that the king knows of, oldest first: not one about a
## member he did not see, unless he sees him now, nor one to or from a stage whose secret
## nobody has found out.
static func known_log(repo: DataRepository, state: GameState, faction: String) -> Array:
	var f := state.factions[faction]
	var out: Array = []
	var at := repo.faction_stages[f.stage].rank   # the stage after the line read, from the last one back
	var secret: Array = repo.faction_stages.keys().filter(func(stage: String) -> bool:
		return __hidden(repo, state, faction, stage)).map(func(stage: String) -> int:
			return repo.faction_stages[stage].rank)
	for i in range(f.history.size() - 1, -1, -1):
		var line: Dictionary = f.history[i]
		var who := String(line["who"])
		if String(line["kind"]) == "stage":
			var before := at - int(line["delta"])
			var kept := at in secret or before in secret
			at = before
			if kept:
				continue
		elif line.get("hidden", false) and not (f.members.has(who) and not f.members[who].hidden):
			continue
		out.push_front(line)
	return out


## Each member's commitment one step toward his resolve; one whose commitment is
## spent, or who is dead or gone, leaves.
static func __move_members(repo: DataRepository, state: GameState, f: Faction, leader: String) -> void:
	var step := int(repo.bal("faction_commit_step"))
	for who: String in f.member_ids():
		var member := f.members[who]
		if not __may_stand(state, who):
			__go(state, f, who, Msg.make("faction.reason.gone"))
			continue
		member.commitment = int(move_toward(float(member.commitment), float(resolve_of(state, who, leader)), float(step)))
		if who != leader and member.commitment < int(repo.bal("faction_leave_commitment")):
			__go(state, f, who, Msg.make("faction.reason.cooled"))


## Draws in the one person of the realm with the most resolve, if it is enough:
## of the king's family, a noble or a minister, who sits at the council or has a
## tie to the leader, not loyal and not without ambition.
static func __draw_in(repo: DataRepository, state: GameState, f: Faction, leader: String) -> void:
	var realm := repo.resolve_realm("player_realm")
	var best := ""
	var most := int(repo.bal("faction_join_resolve")) - 1
	var ids: Array = state.characters.keys()
	ids.sort()
	for who: String in ids:
		var c: Character = state.characters[who]
		if f.members.has(who) or who in f.left or not c.category in __SETTLED_BY or c.kingdom != realm \
				or int(c.attributes.get("loyalty", 100)) > int(repo.bal("faction_join_max_loyalty")) \
				or int(c.attributes.get("ambition", 0)) < int(repo.bal("faction_join_min_ambition")) \
				or not __may_stand(state, who) \
				or (c.seat == "" and RelationshipGraph.edge(state, who, leader) == null):
			continue
		var resolve := resolve_of(state, who, leader)
		if resolve > most:
			most = resolve
			best = who
	if best != "":
		__enter(state, f, best, int(repo.bal("faction_join_commitment")), false, Msg.make("faction.reason.drawn_in"))


## The faction's power, in hundredths of a point: what its members and their houses
## bring, each as far as he will go, as well as they hold together, and what the state
## gives it.
static func power_of(repo: DataRepository, state: GameState, faction: String) -> int:
	return __power(repo, state, faction, state.factions[faction])


## The same without the members the king does not see: the strength he can know of.
static func known_power(repo: DataRepository, state: GameState, faction: String) -> int:
	var seen := state.factions[faction].clone()
	for who: String in seen.member_ids():
		if seen.members[who].hidden:
			seen.members.erase(who)
	return __power(repo, state, faction, seen)


static func __power(repo: DataRepository, state: GameState, faction: String, f: Faction) -> int:
	var sum := 0
	var houses := {}   # family -> the commitment of its most committed member
	for who: String in f.members:
		var goes := f.members[who].commitment
		var family := (state.characters[who] as Character).family_name
		sum += weight_of(repo, state, who) * goes
		houses[family] = maxi(int(houses.get(family, 0)), goes)
	for family: String in houses:
		sum += men_of(repo, state, family) * int(houses[family])
	var leverage := 0
	for given in leverage_of(repo, state, faction):
		leverage += given.power
	@warning_ignore("integer_division")  # hundredths of a point
	return maxi(0, sum * cohesion_of(repo, state, f) / 1000 + leverage * 100)


## What the state gives the faction or takes from it now: the rows of faction_leverage.csv.
static func leverage_of(repo: DataRepository, state: GameState, faction: String) -> Array[FactionLeverage]:
	return repo.faction_leverage.filter(func(given: FactionLeverage) -> bool:
		return given.faction_id == faction and TriggerDsl.evaluate(given.requires, state, repo))


## The stage after `stage` that the faction may come to; null past its cap.
static func stage_after(repo: DataRepository, faction: String, stage: String) -> FactionStage:
	var next: FactionStage = repo.faction_stages.get(repo.faction_stages[stage].escalates_to)
	return next if next != null and next.rank <= repo.factions[faction].stage_cap else null


## What comes after the stage the king was told of, and from when, as a message; {} at the
## last one, and where he was told of none. Where it stands elsewhere by now, the date is
## the one a king would reckon who knows nothing of it.
static func next_known(repo: DataRepository, state: GameState, faction: String) -> Dictionary:
	var f := state.factions[faction]
	if f.told == "":
		return {}
	var next := stage_after(repo, faction, f.told)
	if next == null:
		return {}
	var from := f.stage_tick + repo.faction_stages[f.told].least_ticks if f.stage == f.told else 0
	return Msg.make("letter.text.faction_next", {"next": next.named(),
		"date": Calendar.month(maxi(from, state.tick + 1))})


## The factions the king knows `who` to stand in, sorted.
static func known_of(repo: DataRepository, state: GameState, who: String) -> Array:
	var ids: Array = state.factions.keys().filter(func(faction: String) -> bool:
		var f := state.factions[faction]
		return repo.factions.has(faction) and f.stands() and f.told != "" and f.members.has(who) and not f.members[who].hidden)
	ids.sort()
	return ids


## The factions `who` stands in, whether the king knows it or not, sorted.
static func all_of(state: GameState, who: String) -> Array[String]:
	var ids: Array[String] = state.factions.keys()
	ids.sort()
	return ids.filter(func(faction: String) -> bool:
		return stands(state, faction) and state.factions[faction].members.has(who))


## Whether the king has seen `who` in `faction`, where he stands or has stood.
static func was_seen(state: GameState, faction: String, who: String) -> bool:
	if not state.factions.has(faction):
		return false
	var f := state.factions[faction]
	return (f.members.has(who) and not f.members[who].hidden) \
		or f.history.any(func(line: Dictionary) -> bool: return String(line["who"]) == who and not line.get("hidden", false))


## How well the members hold together, per mille: less for each one more, for each
## pair of rivals and for how far apart their ideologies lie.
static func cohesion_of(repo: DataRepository, state: GameState, f: Faction) -> int:
	var ids: Array = f.member_ids()
	var rivals := 0
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			if RelationshipGraph.feeling(state, ids[i], ids[j]) < 0.0 \
					and RelationshipGraph.feeling(state, ids[j], ids[i]) < 0.0:
				rivals += 1
	var spread := 0.0
	for axis: String in AuthoredPerson.AXES:
		var stands_at := ids.map(func(id: String) -> float: return float((state.characters[id] as Character).ideology.get(axis, 0)))
		spread += (float(stands_at.max()) - float(stands_at.min())) / 200.0 / AuthoredPerson.AXES.size()
	var held := 1.0 - repo.bal("faction_cohesion_member") * (ids.size() - 1) \
		- repo.bal("faction_cohesion_rivals") * rivals - repo.bal("faction_cohesion_spread") * spread
	return roundi(maxf(held, repo.bal("faction_cohesion_min")) * 1000.0)


## One stage up once it has stood out the stage's months and has the next one's
## power, never past the faction's cap, nor past a stage whose beat the king has yet
## to hear; one stage down when it has lost the power of its own.
static func __settle_stage(repo: DataRepository, state: GameState, faction: String) -> void:
	var f := state.factions[faction]
	var at := repo.faction_stages[f.stage]
	var power := power_of(repo, state, faction)
	var next := stage_after(repo, faction, f.stage)
	var to: FactionStage = null
	if not at.borne_by(power):
		to = repo.faction_stages.get(at.deescalates_to)
	elif next != null and state.tick - f.stage_tick >= at.least_ticks and next.borne_by(power) \
			and not __waits(repo, state, faction, f.stage):
		to = next
	if to == null:
		return
	__log(state, f, "stage", "", to.rank - at.rank,
		Msg.make("faction.reason.stronger" if to == next else "faction.reason.weaker"))
	f.stage = to.stage_code
	f.stage_tick = state.tick


## The letter about a stage the king has not been told of, where it can be seen:
## by anybody, or by a Spymaster; a stage with a secret beat, once the king has heard it.
static func __tell(repo: DataRepository, state: GameState, faction: String) -> void:
	var f := state.factions[faction]
	if f.told == f.stage \
			or (not repo.faction_stages[f.stage].seen_by_all and not state.council.has("spymaster")) \
			or __hidden(repo, state, faction, f.stage):
		return
	f.told = f.stage
	MissiveLog.add(repo, state, MissiveWriter.faction_stage(repo, state, faction))


## Whether the faction has a beat at `stage` that the king has yet to hear, one it
## brings itself: a faction that keeps a secret waits for nobody to find it out.
static func __waits(repo: DataRepository, state: GameState, faction: String, stage: String) -> bool:
	return __unheard(repo, state, faction, stage, false)


## Whether the faction keeps a secret at `stage` that nobody has found out.
static func __hidden(repo: DataRepository, state: GameState, faction: String, stage: String) -> bool:
	return __unheard(repo, state, faction, stage, true)


static func __unheard(repo: DataRepository, state: GameState, faction: String, stage: String, secret: bool) -> bool:
	return repo.faction_beats.any(func(beat: FactionBeat) -> bool:
		return beat.faction_id == faction and beat.stage == stage and beat.secret == secret \
			and not state.factions[faction].heard.has(stage))


## Each beat goes before the council once, when the faction first stands at its
## stage or past it and no earlier than the story allows; one a month. A secret one
## is looked for every month the faction stands at that very stage, until its branch
## opens a scene. A beat without a stage is looked for the same way at every stage; an
## ending, which closes the faction's story, not while the faction keeps a secret at
## its own. None is brought while an earlier one still waits for its council.
static func __bring(repo: DataRepository, state: GameState, faction: String) -> void:
	if __in_council(repo, state):
		return
	var f := state.factions[faction]
	var stands_at := repo.faction_stages[f.stage].rank
	for beat in repo.faction_beats:
		if beat.faction_id != faction or f.heard.has(beat.key()) or not beat.in_season(state.tick):
			continue
		if beat.ending and __hidden(repo, state, faction, f.stage):
			continue
		if beat.stage != "" and (stands_at < repo.faction_stages[beat.stage].rank or (beat.secret and beat.stage != f.stage)):
			continue
		if EventEffects.apply("branch:" + beat.branch, state, repo).is_empty() and (beat.secret or beat.stage == ""):
			continue
		f.heard[beat.key()] = state.tick
		return


## Whether a beat that a faction brought has yet to be answered.
static func __in_council(repo: DataRepository, state: GameState) -> bool:
	return is_beat(repo, PendingEvent.id_of(state.pending_event)) \
		or state.event_state.scheduled.any(func(beat: EventState.Beat) -> bool: return is_beat(repo, beat.event_id))
