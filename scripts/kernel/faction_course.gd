class_name FactionCourse
extends RefCounted
## The factions' month (COUNCIL_SYSTEM.md, "Factions"; PROLOGUE_ACTS.md §7.3): how strong each is and how well it
## holds together, who comes and goes, the stage it reaches, and the letter and the beat that bring it before
## the king. Who stands in one is FactionSystem's.
##
## Power is kept in hundredths and cohesion per mille, both whole, so a stage is never decided by a rounding.


const OPEN_REVOLT := "open_revolt"   # the stage of a faction in arms (Revolts)
const DEPOSITION := "deposition"     # and of one that has won
const __SETTLED_BY := ["family", "relative", "noble", "council"]   # who may be drawn in


## The month of every faction that stands: a leader who is dead or gone ends it;
## its members' commitment moves, some leave, one may be drawn in; then its stage,
## the letter about it and the beat it brings. One in arms, or that has won, draws nobody in and keeps its stage.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	for faction: String in __in_order(repo, state):
		if not FactionSystem.stands(state, faction):
			RevoltHostage.release(repo, state, faction)
			continue
		var f := state.factions[faction]
		var leader := FactionSystem.leader_of(repo, state, faction)
		if not FactionSystem.may_stand(state, leader):
			FactionSystem.end(repo, state, faction, Msg.make("faction.reason.leaderless"))
			continue
		__move_members(repo, state, f, leader)
		if not Revolt.keeps_stage(state, faction):
			__draw_in(repo, state, faction, leader)
			__settle_stage(repo, state, faction)
		__tell(repo, state, faction)
		__bring(repo, state, faction)


## The factions of the state in the order they settle the month: those of the story first, so that one that
## formed by itself neither keeps anybody from them nor speaks before them.
static func __in_order(repo: DataRepository, state: GameState) -> Array[String]:
	var ids: Array[String] = state.factions.keys()
	ids.sort()
	ids = ids.filter(func(faction: String) -> bool: return repo.factions.has(faction))
	var by_itself := func(faction: String) -> bool: return repo.factions[faction].forms_by_itself()
	var ordered := ids.filter(func(faction: String) -> bool: return not by_itself.call(faction))
	ordered.append_array(ids.filter(by_itself))
	return ordered


## Each member's commitment one step toward his resolve; one whose commitment is
## spent, or who is dead or gone, leaves.
static func __move_members(repo: DataRepository, state: GameState, f: Faction, leader: String) -> void:
	var step := int(repo.bal("faction_commit_step"))
	for who: String in f.member_ids():
		var member := f.members[who]
		if not FactionSystem.may_stand(state, who):
			FactionSystem.let_go(state, f, who, Msg.make("faction.reason.gone"))
			continue
		member.commitment = int(move_toward(float(member.commitment), float(FactionSystem.resolve_of(state, who, leader)), float(step)))
		if who != leader and member.commitment < int(repo.bal("faction_leave_commitment")):
			FactionSystem.let_go(state, f, who, Msg.make("faction.reason.cooled"))


## Draws in the one person of the realm with the most resolve, if it is enough.
static func __draw_in(repo: DataRepository, state: GameState, faction: String, leader: String) -> void:
	var f := state.factions[faction]
	var best := ""
	var most := int(repo.bal("faction_join_resolve")) - 1
	var ids: Array = state.characters.keys()
	ids.sort()
	for who: String in ids:
		if not __may_be_drawn_in(repo, state, faction, leader, who):
			continue
		var resolve := FactionSystem.resolve_of(state, who, leader)
		if resolve > most:
			most = resolve
			best = who
	if best != "":
		FactionSystem.enter(state, f, best, int(repo.bal("faction_join_commitment")), false, Msg.make("faction.reason.drawn_in"))


static func __may_be_drawn_in(repo: DataRepository, state: GameState, faction: String, leader: String, who: String) -> bool:
	var f := state.factions[faction]
	return not f.members.has(who) and not who in f.left and may_join(repo, state, faction, leader, who)


## Whether a faction of the story stands that may yet draw `who` in, however far from it he is today.
static func story_calls(repo: DataRepository, state: GameState, who: String) -> bool:
	return state.factions.keys().any(func(faction: String) -> bool:
		return repo.factions.has(faction) and FactionSystem.stands(state, faction) and not repo.factions[faction].forms_by_itself() \
			and __may_be_drawn_in(repo, state, faction, FactionSystem.leader_of(repo, state, faction), who))


## Whether `who` may stand in `faction` beside `leader`: of the king's family, a noble or a minister of the
## realm, who sits at the council or has a tie to the leader. One of the story wins only who is not loyal
## and not without ambition; one that formed by itself, whoever shares its grievance, stands in no other and
## is in nobody's hands.
static func may_join(repo: DataRepository, state: GameState, faction: String, leader: String, who: String) -> bool:
	var c: Character = state.characters[who]
	if not c.category in __SETTLED_BY or c.kingdom != repo.resolve_realm("player_realm") or not FactionSystem.may_stand(state, who) \
			or (c.seat == "" and Tie.edge(state, who, leader) == null):
		return false
	var rule := repo.factions[faction]
	if rule.forms_by_itself():
		return Grievances.has(repo, state, who, rule) and FactionSystem.all_of(state, who).is_empty() \
			and not c.is_held() and not MilitaryIndex.is_captive(state, who)
	return int(c.attributes.get("loyalty", 100)) <= int(repo.bal("faction_join_max_loyalty")) \
		and int(c.attributes.get("ambition", 0)) >= int(repo.bal("faction_join_min_ambition"))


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


## How well the members hold together, per mille: less for each one more, for each
## pair of rivals and for how far apart their ideologies lie.
static func cohesion_of(repo: DataRepository, state: GameState, f: Faction) -> int:
	var ids: Array = f.member_ids()
	var rivals := 0
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			if Tie.feeling(state, ids[i], ids[j]) < 0.0 \
					and Tie.feeling(state, ids[j], ids[i]) < 0.0:
				rivals += 1
	var spread := 0.0
	for axis: String in AuthoredPerson.AXES:
		var stands_at := ids.map(func(id: String) -> float: return float((state.characters[id] as Character).ideology.get(axis, 0)))
		spread += (float(stands_at.max()) - float(stands_at.min())) / 200.0 / AuthoredPerson.AXES.size()
	var held := 1.0 - repo.bal("faction_cohesion_member") * (ids.size() - 1) \
		- repo.bal("faction_cohesion_rivals") * rivals - repo.bal("faction_cohesion_spread") * spread
	return roundi(maxf(held, repo.bal("faction_cohesion_min")) * 1000.0)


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
	for code: String in HouseMen.regiments_of(repo, state, family):
		men += ArmySystem.living_count(repo, state, code)
	@warning_ignore("integer_division")  # whole points
	return men / maxi(1, int(repo.bal("faction_men_per_point")))


## The faction takes up arms (Revolts.open): it stands at open revolt, whatever its power and its
## cap, and the king is told, with `news` of the day itself. No month moves its stage or draws anybody in until the war is over.
static func rise(repo: DataRepository, state: GameState, faction: String, reason: Variant, news: Array[Missive.Fact]) -> void:
	__set_stage(repo, state, faction, OPEN_REVOLT, reason)
	__tell(repo, state, faction, news)


## The faction has taken the crown: the game is lost (chapter_cards.csv, "The Crown Is Lost"). False,
## and nothing done, unless its revolt was lost by the king. No letter tells of it: the scene does.
static func depose(repo: DataRepository, state: GameState, faction: String, reason: Variant) -> bool:
	if not FactionSystem.stands(state, faction) or not Revolts.stands(state, faction, Revolt.LOST, 0):
		return false
	__set_stage(repo, state, faction, DEPOSITION, reason)
	state.factions[faction].told = DEPOSITION
	return true


static func __set_stage(repo: DataRepository, state: GameState, faction: String, stage: String, reason: Variant) -> void:
	var f := state.factions[faction]
	FactionSystem.log_line(state, f, "stage", "", repo.faction_stages[stage].rank - repo.faction_stages[f.stage].rank, reason)
	f.stage = stage
	f.stage_tick = state.tick


## One stage up once it has stood out the stage's months and has the next one's
## power, never past the faction's cap, nor past a stage whose beat the king has yet
## to hear; one stage down when it has lost the power of its own.
static func __settle_stage(repo: DataRepository, state: GameState, faction: String) -> void:
	var f := state.factions[faction]
	var at := repo.faction_stages[f.stage]
	var power := power_of(repo, state, faction)
	var next := FactionSystem.stage_after(repo, faction, f.stage)
	var to: FactionStage = null
	if not at.borne_by(power):
		to = repo.faction_stages.get(at.deescalates_to)
	elif next != null and state.tick - f.stage_tick >= at.least_ticks and next.borne_by(power) \
			and not __waits(repo, state, faction, f.stage):
		to = next
	if to == null:
		return
	FactionSystem.log_line(state, f, "stage", "", to.rank - at.rank,
		Msg.make("faction.reason.stronger" if to == next else "faction.reason.weaker"))
	f.stage = to.stage_code
	f.stage_tick = state.tick


## The letter about a stage the king has not been told of, where it can be seen:
## by anybody, or by a Spymaster; a stage with a secret beat, once the king has heard it. `news` is
## what it says besides.
static func __tell(repo: DataRepository, state: GameState, faction: String, news: Array[Missive.Fact] = []) -> void:
	var f := state.factions[faction]
	if f.told == f.stage \
			or (not repo.faction_stages[f.stage].seen_by_all and not state.council.has("spymaster")) \
			or __hidden(repo, state, faction, f.stage):
		return
	f.told = f.stage
	var letter := RealmLetters.faction_stage(repo, state, faction)
	letter.facts.append_array(news)
	MissiveLog.add(repo, state, letter)


## Each beat goes before the council once, when the faction first stands at its
## stage or past it and no earlier than the story allows; one a month. A secret one
## is looked for every month the faction stands at that very stage, until its branch
## opens a scene. A beat without a stage is looked for the same way at every stage; an
## ending, which closes the faction's story, not while the faction keeps a secret at
## its own. None is brought while an earlier one still waits for its council.
static func __bring(repo: DataRepository, state: GameState, faction: String) -> void:
	if FactionSystem.scene_waits(repo, state, not repo.factions[faction].forms_by_itself()):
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


## The king learns that `who` stands in `faction`, and sees him there from now on. Of a faction
## he was never told of, he is told with it. Nothing for one who does not stand in it.
static func find_out(repo: DataRepository, state: GameState, faction: String, who: String, reason: Variant) -> void:
	if not FactionSystem.stands(state, faction) or not state.factions[faction].members.has(who):
		return
	var f := state.factions[faction]
	f.members[who].hidden = false
	FactionSystem.log_line(state, f, "found", who, 0, reason)
	if f.told == "":
		__tell(repo, state, faction)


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
