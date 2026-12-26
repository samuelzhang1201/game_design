class_name FactionSystem
extends RefCounted
## The factions at court (COUNCIL_SYSTEM.md, "Factions"; PROLOGUE_ACTS.md §7.3):
## who stands in one, how far each will go for it, and the stage it has reached.
## An event effect founds one (EventEffects `faction_found`); once a month
## FactionCourse moves its members and its stage. Rows: data/council/factions.csv,
## faction_escalation.csv, faction_beats.csv. No random number.

const LEADERS_TIE := 50.0      # a leader stands by himself
const ALL := "all"
const __KING := "you"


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
	enter(state, f, rule.leader, commitment, false, why)
	for named: String in members:
		var who := named.trim_prefix("?")
		if who != "" and may_stand(state, who):
			enter(state, f, who, commitment, named.begins_with("?"), why)
	return true


## Who leads `faction`, whether it still stands or is over.
static func leader_of(repo: DataRepository, _state: GameState, faction: String) -> String:
	return repo.factions[faction].leader


## Whether `faction` stands: founded and not over.
static func stands(state: GameState, faction: String) -> bool:
	return state.factions.has(faction) and state.factions[faction].stands()


## `who` stands with `faction` openly, with at least `commitment`. False where the
## faction does not stand or the person is dead or gone from the court.
static func join(state: GameState, faction: String, who: String,
		commitment: int, reason: Variant) -> bool:
	if not stands(state, faction) or who == "" or not may_stand(state, who):
		return false
	var f := state.factions[faction]
	if f.members.has(who):
		f.members[who].hidden = false
		__push(state, f, who, maxi(0, commitment - f.members[who].commitment), reason)
	else:
		enter(state, f, who, commitment, false, reason)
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
	if not stands(state, faction) or who == leader_of(repo, state, faction) \
			or not state.factions[faction].members.has(who):
		return false
	var f := state.factions[faction]
	let_go(state, f, who, reason)
	f.left.append(who)
	return true


## The faction is over: nobody stands in it any longer, and no month moves it. False
## where it does not stand.
static func end(repo: DataRepository, state: GameState, faction: String, reason: Variant) -> bool:
	if not stands(state, faction):
		return false
	state.factions[faction].over_tick = state.tick
	log_line(state, state.factions[faction], "over", leader_of(repo, state, faction), 0, reason)
	return true


## Moves one member's commitment within 0..100 and logs what it moved by, if anything.
static func __push(state: GameState, f: Faction, who: String, delta: int, reason: Variant) -> int:
	var member := f.members[who]
	var by := clampi(member.commitment + delta, 0, 100) - member.commitment
	member.commitment += by
	if by != 0:
		log_line(state, f, "commit", who, by, reason)
	return by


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


## Whether a beat that a faction brought has yet to be answered.
static func scene_waits(repo: DataRepository, state: GameState) -> bool:
	return is_beat(repo, PendingEvent.id_of(state.pending_event)) \
		or state.event_state.scheduled.any(func(beat: EventState.Beat) -> bool: return is_beat(repo, beat.event_id))


## How far `who` would go against the king beside `leader`, 0..100: half way for
## one who has no feeling about either, more for a grievance against the king and
## for a tie to the leader. Commitment moves toward it. One who has a feud with the king thinks no
## better of him than that, whatever he has been given since.
static func resolve_of(state: GameState, who: String, leader: String) -> int:
	var tie := LEADERS_TIE if who == leader else Tie.feeling(state, who, leader)
	var regard := float((state.characters[who] as Character).opinion)
	var to_the_king := Tie.edge(state, who, __KING)
	if to_the_king != null and to_the_king.type == Tie.FEUD:
		regard = minf(regard, to_the_king.sentiment)
	return clampi(50 + roundi((tie - regard) / 2.0), 0, 100)


## Whether `who` is a person of the state, alive and not gone from the court.
static func at_court(state: GameState, who: String) -> bool:
	return state.characters.has(who) and not Character.LEFT_COURT in (state.characters[who] as Character).flags \
		and not MilitaryIndex.is_dead(state, who)


## Whether `who` is one of the king's own people within his reach: of his realm, at his court.
static func at_kings_court(repo: DataRepository, state: GameState, who: String) -> bool:
	return who != __KING and at_court(state, who) \
		and (state.characters[who] as Character).kingdom == repo.resolve_realm("player_realm")


## Whether `who` may stand with a faction: a person at court, or one who left it to do so.
static func may_stand(state: GameState, who: String) -> bool:
	return at_court(state, who) or (state.characters.has(who) and not MilitaryIndex.is_dead(state, who)
		and Character.WENT_OVER in (state.characters[who] as Character).flags)


static func enter(state: GameState, f: Faction, who: String, commitment: int, hidden: bool, reason: Variant) -> void:
	var member := Faction.Member.new()
	member.commitment = clampi(commitment, 0, 100)
	member.hidden = hidden
	member.joined_tick = state.tick
	f.members[who] = member
	log_line(state, f, "join", who, member.commitment, reason)


## A member who stands in it no longer. Logged while he still is one, so that the line of
## one the king does not see is marked.
static func let_go(state: GameState, f: Faction, who: String, reason: Variant) -> void:
	log_line(state, f, "leave", who, 0, reason)
	f.members.erase(who)


static func log_line(state: GameState, f: Faction, kind: String, who: String, delta: int, reason: Variant) -> void:
	var line := {"tick": state.tick, "kind": kind, "who": who, "delta": delta, "reason": reason}
	if f.members.has(who) and f.members[who].hidden:
		line["hidden"] = true
	f.history.append(line)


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
