class_name FactionFounding
extends RefCounted
## The factions that form by themselves (COUNCIL_SYSTEM.md, "Factions that form by themselves"): when the
## king's decisions have given ministers the same grievance, the one who will go farthest founds the
## faction whose row in data/council/factions.csv speaks for it. From then on it goes the way of every
## faction (FactionCourse), as far as its `stage_cap`; what ends it before its leader is gone stands here.
## One at a time, and each once in a reign. No random number. Figures: the `faction_found_*` rows of
## data/council/balance.csv.

const __STAGE := "grumbling"
const __ALONE: Array[String] = ["kin_of_king", "amb_ruthless"]


## Ends those that have lost their cause, before all of them settle the month (FactionCourse).
static func end_spent(repo: DataRepository, state: GameState) -> void:
	for faction: String in repo.factions:
		if repo.factions[faction].forms_by_itself() and FactionSystem.stands(state, faction):
			var why := __why_over(repo, state, faction)
			if not why.is_empty():
				FactionSystem.end(repo, state, faction, why)


## Where none stands one may form, once all of them have settled the month: the Duke's party has drawn in
## whom it could.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	if state.tick < int(repo.bal("faction_found_from_tick")) or repo.factions.keys().any(func(faction: String) -> bool:
			return repo.factions[faction].forms_by_itself() and FactionSystem.stands(state, faction)):
		return
	for faction: String in repo.factions:
		if repo.factions[faction].forms_by_itself() and not state.factions.has(faction) \
				and FactionOrders.demand(repo, state, faction) != null and __found(repo, state, faction):
			return


## Founds `faction` where somebody would lead it and another stand with him, or he needs nobody; false
## where not. Those who share his grievance beside the first of them may be drawn in later.
static func __found(repo: DataRepository, state: GameState, faction: String) -> bool:
	for founder in __founders(repo, state, faction):
		var others := __sharers(repo, state, faction, founder)
		if not others.is_empty() or __goes_alone(state, founder):
			return FactionSystem.found(repo, state, faction, __STAGE, int(repo.bal("faction_found_commitment")),
				others.slice(0, 1), founder)
	return false


## The ministers who would lead it, who will go farthest first: they have its grievance, are neither
## loyal nor without ambition, and are nobody whom a faction of the story may yet draw in.
static func __founders(repo: DataRepository, state: GameState, faction: String) -> Array[String]:
	var out: Array[String] = []
	for who: String in state.council.values():
		var c: Character = state.characters[who]
		if int(c.attributes.get("loyalty", 100)) <= int(repo.bal("faction_found_max_loyalty")) \
				and int(c.attributes.get("ambition", 0)) >= int(repo.bal("faction_found_min_ambition")) \
				and __is_free(repo, state, faction, who, who):
			out.append(who)
	return __by_resolve(state, out, "")


## Who would stand with `founder`, who will go farthest first.
static func __sharers(repo: DataRepository, state: GameState, faction: String, founder: String) -> Array[String]:
	var out: Array[String] = []
	for who: String in state.characters:
		if who != founder and __is_free(repo, state, faction, founder, who):
			out.append(who)
	return __by_resolve(state, out, founder)


static func __is_free(repo: DataRepository, state: GameState, faction: String, leader: String, who: String) -> bool:
	return FactionCourse.may_join(repo, state, faction, leader, who) and not FactionCourse.story_calls(repo, state, who)


## `people` by how far each would go beside `leader`, or as the leader himself for "", then by id.
static func __by_resolve(state: GameState, people: Array[String], leader: String) -> Array[String]:
	var goes := {}
	for who in people:
		goes[who] = FactionSystem.resolve_of(state, who, who if leader == "" else leader)
	people.sort_custom(func(a: String, b: String) -> bool: return goes[a] > goes[b] if goes[a] != goes[b] else a < b)
	return people


## Whether `who` would found a faction with nobody beside him: the king's own blood, or one whom nothing stops.
static func __goes_alone(state: GameState, who: String) -> bool:
	return __ALONE.any(func(kind: String) -> bool: return kind in (state.characters[who] as Character).traits)


## Why a faction that formed by itself is over, {} while it is not: it has what it asked for, its leader has
## made his peace with the king, or nobody stands with him any longer.
static func __why_over(repo: DataRepository, state: GameState, faction: String) -> Dictionary:
	var leader := FactionSystem.leader_of(repo, state, faction)
	if FactionOrders.demand(repo, state, faction) == null:
		return Msg.make("faction.reason.has_it")
	if (state.characters[leader] as Character).opinion >= int(repo.bal("faction_found_peace_opinion")):
		return Msg.make("faction.reason.made_peace")
	if state.factions[faction].members.size() == 1 and not __goes_alone(state, leader):
		return Msg.make("faction.reason.alone")
	return {}
