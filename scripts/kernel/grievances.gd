class_name Grievances
extends RefCounted
## What the king's decisions have set a minister against (COUNCIL_SYSTEM.md, "Factions that form by
## themselves"): on which axis, and on which side of it he stands. Read from the reasons in his opinion
## log (OpinionDrift.apply), so nothing is saved but the log. Only decisions leave such a reason, and they
## move only those who sit at the council; of anybody else it can be asked which way he leans. No random
## number. Figures: the `grievance_*` rows of data/council/balance.csv.


## How far the decisions of the last `grievance_months` have moved `who`'s opinion of the king down on
## `axis`, what pleased him there counted against it; 0 where they pleased him as much.
static func weight(repo: DataRepository, state: GameState, who: String, axis: String) -> int:
	var after := state.tick - int(repo.bal("grievance_months"))
	var moved := 0
	var log := (state.characters[who] as Character).opinion_log
	for i in range(log.size() - 1, -1, -1):
		var entry := log[i]
		if entry.tick <= after:
			break
		if Msg.key_of(entry.reason) == OpinionDrift.REASON and entry.reason["params"]["axis"] == axis:
			moved += int(entry.delta)
	return maxi(0, -moved)


## How far the views of `who` lie on `side` of `axis` (1 or -1), below 0 on the other side.
static func leaning(state: GameState, who: String, axis: String, side: int) -> int:
	return int((state.characters[who] as Character).ideology.get(axis, 0)) * side


## Whether `who` thinks little enough of the king to stand up for a grievance on `side` of `axis`, and has
## it: a minister by what the decisions did to him, `grievance_least` or more; anybody else, whom they do
## not move, by leaning that way by `grievance_lean` or more.
static func has(repo: DataRepository, state: GameState, who: String, axis: String, side: int) -> bool:
	var c: Character = state.characters[who]
	if c.opinion > int(repo.bal("grievance_max_opinion")):
		return false
	if c.seat == "":
		return leaning(state, who, axis, side) >= int(repo.bal("grievance_lean"))
	return leaning(state, who, axis, side) > 0 and weight(repo, state, who, axis) >= int(repo.bal("grievance_least"))
