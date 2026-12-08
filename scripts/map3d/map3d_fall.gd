class_name Map3DFall
extends RefCounted
## A lost group falls IN THE DUEL (spec 2026-11-16-infantry-duel-animation-design.md;
## owner: 前排倒，后排补位). The kernel trims a unit's losses from the tail of its
## saved rows, a flank figure; the view shows the fall on a duelling front
## figure instead and walks the removed figure up into its place, so the falls
## equal the removed groups and, the walk done, every saved row has its figure.
## Pure and hashed (Map3DMarchLag.unit); view-only.


## One {removed, faller} per slot in `removed` (in order): `faller` a distinct
## slot of `paired` still in `kept`, picked by hash; a removed slot that is
## itself paired, or none left, falls where it stands (`faller` == `removed`). `n` counts this unit's
## earlier losses, so successive losses pick afresh.
static func plan(code: String, removed: Array, paired: Array, kept: Array, n: int) -> Array:
	var free: Array = paired.filter(func(slot: int) -> bool: return slot in kept)
	free.sort()
	var out: Array = []
	for slot: int in removed:
		var faller := slot  # a removed duellist is already in the duel: it falls as itself
		if not slot in paired and not free.is_empty():
			var k := mini(int(Map3DMarchLag.unit("%s|fall|%d|%d" % [code, slot, n]) * free.size()), free.size() - 1)
			faller = int(free[k])
			free.remove_at(k)
		out.append({"removed": slot, "faller": faller})
	return out


## A fallen body's opacity: whole for `hold_s`, then gone linearly over `fade_s`.
static func alpha(elapsed: float, hold_s: float, fade_s: float) -> float:
	return Map3DCourierRide.alpha(elapsed - hold_s, fade_s)


## How many falls a loss owes beyond its `removed` groups: its men are added
## to the piece's `fall_men` and each whole `per` owes one. An arm with no
## DEATH clip (`dies` false) owes none (its fallers would only blink out).
static func extra_falls(piece: Dictionary, sampled: Dictionary, removed: int, per: int, dies: bool) -> int:
	var men := func(rows: Array) -> int: return rows.reduce(func(n: int, row: Dictionary) -> int: return n + int(row["count"]), 0)
	var lost: int = int(piece.get("fall_men", 0)) + men.call(piece.get("groups", [])) - men.call(sampled.get("rows", []))
	per = maxi(per, 1)
	piece["fall_men"] = lost % per
	@warning_ignore("integer_division")
	return maxi(0, lost / per - removed) if dies else 0


## One fall shown on a duellist for men lost with no group removed: the rear
## figure of `standing` (slots in row order; one out of the duel first) walks
## up into a duellist's row, picked by Map3DFall.plan. With no duellist standing
## (archers against archers: the men were shot, spec 2026-12-03-ranged-duel-at-range-design.md
## R3 中箭倒下) a figure of the front half of the rest falls instead (Map3DVolleys.pierce
## strikes him with an arrow). {} when the walker stands alone.
static func rear_fall(code: String, standing: Array, paired: Array, n: int) -> Dictionary:
	var free: Array = standing.filter(func(slot: int) -> bool: return not slot in paired)
	if standing.is_empty():
		return {}
	var walker := int((free if not free.is_empty() else standing).back())
	var rest: Array = standing.filter(func(slot: int) -> bool: return slot != walker)
	var fallers: Array = paired.filter(func(slot: int) -> bool: return slot in rest)
	if fallers.is_empty():
		fallers = rest.slice(0, ceili(rest.size() / 2.0))
	var row: Dictionary = plan(code + "|rear", [walker], fallers, standing, n)[0]
	return {} if int(row["faller"]) == walker else row





## plan's rows applied to `previous` (slot -> child): a faller's
## child is taken out as the body (`walker` the child walking up, so one with no
## duel pair can hold him back) and the removed slot's child stands for its
## row instead (its walk then brings it there); one falling as itself is taken out.
static func fall_swap(previous: Dictionary, rows: Array) -> Array:
	var bodies: Array = []
	for row: Dictionary in rows:
		var removed := int(row["removed"])
		var faller := int(row["faller"])
		if not previous.has(removed):
			continue
		if faller != removed and previous.has(faller):
			bodies.append(previous[faller])
			(previous[faller] as Dictionary)["walker"] = previous[removed]
			previous[faller] = previous[removed]
			(previous[faller] as Dictionary)["step_up"] = true  # its walk up turns into its way (Map3DDuelDriver._aim)
		else:
			bodies.append(previous[removed])
		previous.erase(removed)
	return bodies


## A falling body's clock (`t`, seconds since its DEATH began) runs on by `delta`. One with no duel
## pair (`key` ""; a man shot down, his `walker` stamped by fall_swap) holds back the man walking up
## into its row, as Map3DDuelDriver._wait_for_bodies does for a duel: his walk's `t0` keeps up with
## the clock until the body has lain its clip and nearly faded (its hold + fade, less his walk's
## seconds), so he arrives as it is gone.
static func age(body: Dictionary, delta: float, tune: Dictionary) -> void:
	body["t"] = float(body["t"]) + delta
	var walker: Dictionary = (body["child"] as Dictionary).get("walker", {}) if String(body.get("key", "")) == "" else {}
	if not walker.get("step_up", false) or not walker.has("walk"):
		return
	var clip_s := float(body["clip_s"])
	if float(body["t"]) < maxf(clip_s, clip_s + float(tune["fall_hold"]) + float(tune["fall_fade"]) - float(walker["walk"].get("s", 0.0))):
		walker["walk"]["t0"] = float(walker["walk"]["t0"]) + delta


## Whether a new sample only LOST people: the same group size and version, fewer of them.
static func is_loss(piece: Dictionary, sampled: Dictionary) -> bool:
	var was: Array = piece.get("sample_key", [])
	var now: Array = sampled.get("key", [])
	if was.size() < 2 or now.size() < 2 or was.slice(-2) != now.slice(-2):
		return false
	var men := func(rows: Array) -> int: return rows.reduce(func(n: int, row: Dictionary) -> int: return n + int(row["count"]), 0)
	return men.call(sampled.get("rows", [])) < men.call(piece.get("groups", []))
