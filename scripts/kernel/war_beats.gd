class_name WarBeats
extends RefCounted
## The war beat a raiding host leaves behind it (docs/design/PROLOGUE_ACTS.md
## §3.5): once the host has left the crown's land for good, the chapter branch
## FORAY_BRANCH (data/story/chapter_branches.csv) reads what it did and puts the
## beat's variant on the event queue, due at once. A lost town's beat is
## DefeatSystem's. Once a host. No random number.
##
## Mind fields (GameState.ai_hosts[h], saved), each absent until it happens:
## `field_lost_day` (the last day the host left the crown a battle's field),
## `beat_day` (the day its beat was scheduled).

const FORAY_BRANCH := "war_br_foray"


## Once a day, after the day's battles (`battle_events`) and raids.
static func settle_day(repo: DataRepository, state: GameState, battle_events: Array = []) -> void:
	_note_lost_fields(state, battle_events)
	for h: String in EnemyAi.host_codes(state):
		var mind: Dictionary = state.ai_hosts[h]
		if EnemyAi.role_of(repo, h) != EnemyAi.ROLE_RAIDER or mind.has("beat_day") or not gone(repo, state, h):
			continue
		mind["beat_day"] = state.absolute_day()
		EventEffects.apply("branch:" + FORAY_BRANCH, state, repo)


## Marks every host that lost a battle ended today: a column of it left the
## battle, routed or withdrawing, and the other side kept the field (__field_kept_by).
static func _note_lost_fields(state: GameState, battle_events: Array) -> void:
	var winners := {}
	for e: Dictionary in battle_events:
		if String(e.get("kind", "")) == "end":
			winners[int(e["battle_id"])] = __field_kept_by(e)
	for e: Dictionary in battle_events:
		var winner := String(winners.get(int(e.get("battle_id", -1)), ""))
		for l: Dictionary in e.get("left", []):
			var h := String((state.foes.get(String(l["code"]), {}) as Dictionary).get("host", ""))
			if winner != "" and String(l.get("side", winner)) != winner and state.ai_hosts.has(h):
				state.ai_hosts[h]["field_lost_day"] = state.absolute_day()


## The side that kept the field of the battle `end` closes, "" for neither: its winner, or, where the
## battle was fought and then ended "withdrawn" (BattleSystem's quiet end, which names no winner), the
## side with a unit that did not draw off when every unit of the other did.
static func __field_kept_by(end: Dictionary) -> String:
	if String(end["winner"]) != "" or end.get("why", "") != "withdrawn" or int(end["rounds"]) == 0:
		return String(end["winner"])
	var gone_codes: Array = (end["left"] as Array).map(func(l: Dictionary) -> String: return String(l["code"]))
	var standing := BattleSystem.SIDES.filter(func(side: String) -> bool:
		return (end[side] as Array).any(func(code: String) -> bool: return not code in gone_codes))
	return String(standing[0]) if standing.size() == 1 else ""


## Whether a host that crossed the border is over: it has no man left to fight,
## or it is going home and no column of it fights or stands on the crown's land.
static func gone(repo: DataRepository, state: GameState, host: String) -> bool:
	var mode := String((state.ai_hosts[host] as Dictionary)["mode"])
	if mode == EnemyAi.MODE_ASSEMBLE:
		return false
	var live := EnemyAi.live_regiments(repo, state, host)
	if live.is_empty():
		return true
	if not mode in EnemyAi.HOMEWARD:
		return false
	var player := repo.resolve_realm("player_realm")
	for c: String in live:
		if not BattleSystem.battle_of(state, c).is_empty() or MapOwnership.owner_of(repo, state,
				ArmyTerrain.province_of(repo, state, Units.row(repo, c, state))) == player:
			return false
	return true
