class_name DefeatSystem
extends RefCounted
## What a lost town costs the crown — never a Game Over: the campaign plays on.
## SiegeSystem.capture calls on_town_lost once the town's manors have moved.
##
##  1. the treasury: battle_defeat_treasury_permille of a POSITIVE treasury,
##     whole gold rounded down (treasury x permille / 1000), one ledger line
##     (WorldLedger.apply, source "defeat", reason "lost <town> to <host>");
##     an empty or indebted treasury loses nothing more, and a share of a
##     positive one never makes it negative;
##  2. the people: battle_defeat_morale points of metrics.peasant_contentment,
##     as far as the schema's floor lets it fall (WorldLedger, reason "−N: lost
##     <town> to the raiders", N what actually falls); none left to fall, no line;
##  3. the council: each seat's opinion moves by
##     −round(battle_defeat_opinion x (1 + OpinionDrift.weight(BATTLE_LOST, seat)))
##     — the existing drift weight (ideology alignment x policy_sensitivity x
##     (1 − pragmatism)) of the BATTLE_LOST signature (data/realm/action_signatures.csv),
##     so a seat that prizes arms and reach takes it harder; never a gain;
##     reason in OpinionDrift's form "lost <town> to the raiders (opposes, <axis>)";
##  4. the beat: the fixed-prose chapter beat EVENT_ID is scheduled for the
##     next roll (event_state.scheduled, as a chain's `schedule:` op does),
##     unless one already waits there. Its scene is about the raider realm, so a
##     town the rebels take brings none: the letters tell of it.
##
## Once per loss: GameState.town_losses keeps a TownTake.Loss; the same key
## again does nothing. Taking the town back (liberation) calls nothing here, so
## nothing is refunded. Whole numbers but the drift weight, no random number.

const EVENT_ID := "war_01"
## Every beat the kernel fires off the war (WarBeats' too); EventSystem opens a
## due one after the council's chain beat is answered.
const BEAT_PREFIX := "war_"
## The war beats this system schedules (a test holds chapter_events' war_*
## rows to this list: no dead war beat).
const BEATS := [EVENT_ID]
const SIGNATURE := "BATTLE_LOST"
const SOURCE := "defeat"


## The loss of `town_code` to `host_code` today: the four costs above. Returns
## [] for a loss already paid, else one event {kind "defeat_town_lost", town,
## host, day, gold (taken from the treasury), morale (points taken), opinion
## [{character_id, delta, reason}], event_id (the beat scheduled, "" if one
## already waited or the rebels took the town)}.
static func on_town_lost(repo: DataRepository, state: GameState, town_code: String, host_code: String) -> Array:
	var day := state.absolute_day()
	for l: TownTake.Loss in state.town_losses:
		if l.is_loss(town_code, host_code, day):
			return []
	state.town_losses.append(TownTake.Loss.lost(town_code, host_code, day))
	return [{"kind": "defeat_town_lost", "town": town_code, "host": host_code, "day": state.absolute_day(),
		"gold": _treasury(repo, state, town_code, host_code),
		"morale": _morale(repo, state, town_code, host_code),
		"opinion": StateRecord.save_list(_council(repo, state, town_code, host_code)),
		"event_id": _schedule(state, host_code)}]


## The gold a loss takes from `treasury`: permille of it, rounded down; 0 for
## an empty or indebted treasury.
static func treasury_loss(treasury: int, permille: int) -> int:
	if treasury <= 0 or permille <= 0:
		return 0
	@warning_ignore("integer_division")  # whole gold, rounded down
	return treasury * mini(permille, 1000) / 1000


## One seat's blow: −round(base x (1 + weight)), weight in −1..1, so 0..−2 x base.
static func opinion_loss(base: int, w: float) -> int:
	return -roundi(float(base) * (1.0 + clampf(w, -1.0, 1.0)))


## --- inside ------------------------------------------------------------------

static func _treasury(repo: DataRepository, state: GameState, town: String, host_code: String) -> int:
	var gold := treasury_loss(int(state.metrics.get("treasury", 0)), int(repo.bal("battle_defeat_treasury_permille")))
	if gold <= 0:
		return 0
	var out := WorldLedger.apply(repo, state, "metrics.treasury", -float(gold),
		Msg.make("world.reason.town_lost_treasury", {"town": town, "host": SiegeSystem.host_label(repo, state, host_code)}), SOURCE)
	return -int(out.delta)


static func _morale(repo: DataRepository, state: GameState, town: String, host_code: String) -> int:
	var path := "metrics.peasant_contentment"
	var points := float(int(repo.bal("battle_defeat_morale")))
	var now: Variant = WorldFigures.value_of(repo, state, path)
	var row := WorldField.schema_for(repo, path)
	if now == null or row == null:
		return 0
	# what the schema's floor lets fall: the reason names THAT, and nothing
	# that cannot fall writes a line
	var lose := minf(points, float(now) - row.lowest)
	if lose <= 0.0:
		return 0
	var out := WorldLedger.apply(repo, state, path, -lose,
		Msg.make(MissiveLog.told_of(state, host_code, "world.reason.town_lost_morale"), {"points": _points(lose), "town": town}), SOURCE)
	return roundi(-out.delta)


## A figure in a reason: whole as a whole number ("8"), else two places.
static func _points(v: float) -> String:
	return str(int(v)) if v == floorf(v) else String.num(v, 2)


static func _council(repo: DataRepository, state: GameState, town: String, host_code: String) -> Array[Change.OfOpinion]:
	var out: Array[Change.OfOpinion] = []
	var sig := OpinionDrift.signature_for(repo, SIGNATURE, {})
	var base := int(repo.bal("battle_defeat_opinion"))
	var seats: Array = state.council.keys()
	seats.sort()
	for seat: String in seats:
		var id := String(state.council[seat])
		var c: Character = state.characters.get(id)
		if c == null:
			continue
		var delta := opinion_loss(base, OpinionDrift.weight(sig, c) if not sig.is_empty() else 0.0)
		if delta == 0:
			continue
		var axis := OpinionDrift.dominant_axis(sig, c.ideology) if not sig.is_empty() else "realm"
		var reason := Msg.make(MissiveLog.told_of(state, host_code, "opinion.reason.town_lost"), {"town": town, "stance": "opposes", "axis": axis})
		c.change_opinion(delta, reason, state.tick)
		out.append(Change.OfOpinion.new(id, delta, reason))
	return out


static func _schedule(state: GameState, host_code: String) -> String:
	if HostMind.is_rebels(state, host_code):
		return ""
	for beat in state.event_state.scheduled:
		if beat.event_id == EVENT_ID:
			return ""
	EventState.edit_of(state).schedule(EVENT_ID, state.tick)
	return EVENT_ID
