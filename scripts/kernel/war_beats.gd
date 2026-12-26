class_name WarBeats
extends RefCounted
## The war beats the hosts leave behind them, each a branch of
## data/story/chapter_branches.csv that reads the war as it stands and puts one
## variant on the event queue, due at once. A lost town's beat is
## DefeatSystem's. No random number.
##
##  FORAY_BRANCH   once a raiding host has left the crown's land for good
##                 (docs/design/PROLOGUE_ACTS.md §3.5), once a host;
##  SPEARS_BRANCH  once every host of the invasion (RaidHost.INVASION) has
##                 crossed or is kept home, and one has crossed (§4, C0-28);
##  AFTER_BRANCH   in a later month, once every host that crossed is gone, or
##                 `war_aftermath_days` after SPEARS_BRANCH if they are not
##                 (§4.1, C0-29);
##  CHEST_BRANCH   opened by the answers to AFTER_BRANCH's beats (§6b, twist 1).
##
## Mind fields (HostMind, saved), each at rest until it happens:
## `field_lost_day` (the last day the host was beaten: it left the crown a battle's field, with
## enough of its men in it, EnemyAnswer.beaten_by),
## `field_held_by` (who led the crown's units that kept such a field: the ids of
## their commanders, and "you" where the king stood by),
## `came_on_day` (the first day it fought, besieged or raided),
## `beat_day` (the day its beat was scheduled; the invasion's first is on the
## first host that crossed), `after_day` (there too, the day of AFTER_BRANCH).

const FORAY_BRANCH := "war_br_foray"
const SPEARS_BRANCH := "war_br_spears"
const AFTER_BRANCH := "war_br_after"
const CHEST_BRANCH := "war_br_chest"
## Every branch whose beats are the war's.
const BRANCHES := [FORAY_BRANCH, SPEARS_BRANCH, AFTER_BRANCH, CHEST_BRANCH]

## The modes in which a host has reached what it came for.
const __AT_WORK := [HostMind.MODE_SIEGE, HostMind.MODE_RAID, HostMind.MODE_HOLD]


## Once a day, after the day's battles (`battle_events`) and raids.
static func settle_day(repo: DataRepository, state: GameState, battle_events: Array = []) -> void:
	__note_what_they_did(state, battle_events)
	__note_lost_fields(repo, state, battle_events)
	for h: String in HostMind.hosts_in(repo, state, RaidHost.ROLE_RAIDER):
		if state.ai_hosts[h].beat_day >= 0 or not gone(repo, state, h):
			continue
		HostMind.edit_of(state, h).schedule_beat(state.absolute_day())
		EventEffects.apply("branch:" + FORAY_BRANCH, state, repo)
	__settle_invasion(repo, state)


## The invasion's two beats: the news that it has come, and what it left.
static func __settle_invasion(repo: DataRepository, state: GameState) -> void:
	var crossed: Array[String] = []
	for h: String in HostMind.hosts_in(repo, state, RaidHost.INVASION):
		var mind := HostMind.of(state, h)
		if mind.mode != HostMind.MODE_ASSEMBLE or mind.returns > 0:
			crossed.append(h)
		elif mind.kept_home == "":
			return
	if crossed.is_empty():
		return
	var today := state.absolute_day()
	var first := HostMind.edit_of(state, crossed[0])
	if first.beat_day < 0:
		first.schedule_beat(today)
		EventEffects.apply("branch:" + SPEARS_BRANCH, state, repo)
		return
	# the council hears that they have come before it hears how it ended
	var told := first.beat_day
	if first.after_day >= 0 or Calendar.absolute_day(state.tick, 1) <= told:
		return
	if today >= told + int(repo.bal("war_aftermath_days")) \
			or crossed.all(func(h: String) -> bool: return gone(repo, state, h)):
		first.schedule_aftermath(today)
		EventEffects.apply("branch:" + AFTER_BRANCH, state, repo)


## Marks the first day a host fought a battle ended today, besieged or raided.
static func __note_what_they_did(state: GameState, battle_events: Array) -> void:
	var busy := {}
	for h: String in state.ai_hosts:
		if state.ai_hosts[h].mode in __AT_WORK:
			busy[h] = true
	for e: Dictionary in battle_events:
		if String(e.get("kind", "")) != "end" or int(e.get("rounds", 0)) == 0:
			continue
		for side: String in Battle.SIDES:
			for code: String in e.get(side, []):
				busy[__host_of(state, code)] = true
	for h: String in busy:
		if state.ai_hosts.has(h) and state.ai_hosts[h].came_on_day < 0:
			HostMind.edit_of(state, h).came(state.absolute_day())


## Marks every host that lost a battle ended today: a column of it left the
## battle, routed or withdrawing, and the other side kept the field (__field_kept_by). Who kept it is
## noted for any such field, `field_lost_day` only for one the host was beaten on.
static func __note_lost_fields(repo: DataRepository, state: GameState, battle_events: Array) -> void:
	var ends := {}
	for e: Dictionary in battle_events:
		if String(e.get("kind", "")) == "end":
			ends[int(e["battle_id"])] = e
	var lost := {}   # battle id -> host -> its columns that left it
	for e: Dictionary in battle_events:
		var id := int(e.get("battle_id", -1))
		var end: Dictionary = ends.get(id, {})
		var winner := "" if end.is_empty() else __field_kept_by(end)
		for l: Dictionary in e.get("left", []):
			var h := __host_of(state, String(l["code"]))
			if winner == "" or String(l.get("side", winner)) == winner or not state.ai_hosts.has(h):
				continue
			var columns: Array = lost.get_or_add(id, {}).get_or_add(h, [])
			if not String(l["code"]) in columns:
				columns.append(String(l["code"]))
	for id: int in lost:
		var leaders := __leaders(repo, state, ends[id], __field_kept_by(ends[id]))
		var town_held: bool = ends[id].get("town", "") != "" and __field_kept_by(ends[id]) == "def"
		for h: String in lost[id]:
			var mind := HostMind.edit_of(state, h)
			mind.field_was_held_by(leaders)
			if EnemyAnswer.beaten_by(repo, state, h, id, lost[id][h]):
				mind.lost_field(state.absolute_day())
				if not town_held:   # a storm thrown back: the walls did that, not the king
					RevoltClock.lose_heart(repo, state, h)


## Who led the units of `side` that kept the field of the battle `end` closes:
## their commanders in code order, and "you" where the king stood by.
static func __leaders(repo: DataRepository, state: GameState, end: Dictionary, side: String) -> Array[String]:
	var out: Array[String] = []
	var left: Array = (end.get("left", []) as Array).map(func(l: Dictionary) -> String: return String(l["code"]))
	var codes: Array = (end.get(side, []) as Array).duplicate()
	codes.sort()
	for code: String in codes:
		var person := UnitRoster.commander_of(state, code)
		if not code in left and state.regiments.has(code) and person != "" and not person in out:
			out.append(person)
	if KingSystem.attends_event(repo, state, end):
		out.append("you")
	return out


## The host the foe's unit `code` marches with, "" for any other unit.
static func __host_of(state: GameState, code: String) -> String:
	var foe: Regiment = state.foes.get(code)
	return foe.host if foe != null else ""


## The side that kept the field of the battle `end` closes, "" for neither. No field is lost where no
## round was fought, whoever the end names its winner. Else it is the winner's, or, where the battle
## ended "withdrawn" (BattleSystem's quiet end, which names no winner), the side's with a unit that
## did not draw off when every unit of the other did.
static func __field_kept_by(end: Dictionary) -> String:
	if int(end["rounds"]) == 0:
		return ""
	if String(end["winner"]) != "" or end.get("why", "") != "withdrawn":
		return String(end["winner"])
	var gone_codes: Array = (end["left"] as Array).map(func(l: Dictionary) -> String: return String(l["code"]))
	var standing := Battle.SIDES.filter(func(side: String) -> bool:
		return (end[side] as Array).any(func(code: String) -> bool: return not code in gone_codes))
	return String(standing[0]) if standing.size() == 1 else ""


## Whether a host that crossed the border is over: it has no man left to fight,
## or it is going home and no column of it fights or stands on the crown's land, or it is home and gathers
## to come again (EnemyMuster).
static func gone(repo: DataRepository, state: GameState, host: String) -> bool:
	var mode: String = state.ai_hosts[host].mode
	if mode == HostMind.MODE_ASSEMBLE:
		return state.ai_hosts[host].returns > 0
	var live := ArmySystem.live_regiments(repo, state, host)
	if live.is_empty():
		return true
	if not mode in HostMind.HOMEWARD:
		return false
	var player := repo.resolve_realm("player_realm")
	for c: String in live:
		if Battle.of(state, c) != null or MapOwnership.owner_of(repo, state,
				ArmyTerrain.province_of(repo, state, Units.row(repo, c, state))) == player:
			return false
	return true
