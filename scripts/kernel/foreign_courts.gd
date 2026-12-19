class_name ForeignCourts
extends RefCounted
## Each foreign realm's standing toward the crown (docs/design/ECONOMY_SYSTEM.md
## §7): GameState.realms, kingdom -> {standing, band, host_day, gifts, tribute,
## log}. The standing is -100..100; the band is the stance the screens show,
## a row of repo.standing_bands, or a treaty (a pack stance that is no band),
## which never changes. host_day is the absolute day the realm's host last
## crossed the border, -1 for none. A log entry is {tick, delta, reason: Msg}.

## Seeds each foreign kingdom of the pack that has no record: a pack stance
## that is a band seeds that band's `seed`; any other (a treaty) keeps the
## stance as its band, at standing 0.
static func ensure(repo: DataRepository, state: GameState) -> void:
	var realm := repo.resolve_realm("player_realm")
	for kingdom: String in repo.kingdoms:
		if kingdom == realm or state.realms.has(kingdom):
			continue
		var stance := Intel.stance_of(repo, null, kingdom)
		var row := __band_row(repo, stance)
		state.realms[kingdom] = {"standing": int(row.get("seed", 0)), "band": stance, "host_day": -1,
			"gifts": [], "tribute": {}, "log": []}

## The realm's standing, -100..100; 0 for a kingdom without a record.
static func standing(state: GameState, kingdom: String) -> int:
	return int((state.realms.get(kingdom, {}) as Dictionary).get("standing", 0))

## The band the realm shows, as stored; "" for a kingdom without a record.
static func band(state: GameState, kingdom: String) -> String:
	return String((state.realms.get(kingdom, {}) as Dictionary).get("band", ""))

## Moves the realm's standing by delta, within ±100, and logs it with its
## reason; while the realm is locked a rise applies nothing. Then the band
## follows (__reband). Returns the delta that applied.
static func move(repo: DataRepository, state: GameState, kingdom: String, delta: int,
		reason: Dictionary) -> int:
	var r: Dictionary = state.realms[kingdom]
	if delta > 0 and locked(repo, state, kingdom):
		delta = 0
	var was := int(r["standing"])
	r["standing"] = clampi(was + delta, -100, 100)
	var applied := int(r["standing"]) - was
	var log: Array = r["log"]
	log.append({"tick": state.tick, "delta": applied, "reason": reason})
	var keep := maxi(int(repo.bal("house_log_keep")), 1)
	if log.size() > keep:
		r["log"] = log.slice(log.size() - keep)
	__reband(repo, r)
	return applied

## Whether nothing raises the realm's standing: its host has crossed, and a
## host of it is still in the realm or standing_lock_days have not passed.
static func locked(repo: DataRepository, state: GameState, kingdom: String) -> bool:
	var host_day := int((state.realms.get(kingdom, {}) as Dictionary).get("host_day", -1))
	if host_day < 0:
		return false
	return state.absolute_day() < host_day + int(repo.bal("standing_lock_days")) \
		or __host_in_realm(repo, state, kingdom)

## The band moves only past an edge by standing_band_margin: down, when the
## standing is below the current band's min_standing less the margin, into the
## band the standing lies in; up, into the highest band whose min_standing
## plus the margin it reaches. A treaty never moves.
static func __reband(repo: DataRepository, r: Dictionary) -> void:
	var now := __band_row(repo, String(r["band"]))
	if now.is_empty():
		return
	var standing := int(r["standing"])
	var margin := int(repo.bal("standing_band_margin"))
	if standing < int(now["min_standing"]) - margin:
		for row: Dictionary in repo.standing_bands:
			if standing >= int(row["min_standing"]):
				r["band"] = String(row["band"])
				return
		r["band"] = String(repo.standing_bands.back()["band"])
		return
	for row: Dictionary in repo.standing_bands:
		if int(row["min_standing"]) <= int(now["min_standing"]):
			return
		if standing >= int(row["min_standing"]) + margin:
			r["band"] = String(row["band"])
			return

## The row of repo.standing_bands for a band, {} for a treaty.
static func __band_row(repo: DataRepository, band_code: String) -> Dictionary:
	for row: Dictionary in repo.standing_bands:
		if String(row["band"]) == band_code:
			return row
	return {}

## Whether a foe column of the kingdom with men under arms stands in a province
## of the player's realm.
static func __host_in_realm(repo: DataRepository, state: GameState, kingdom: String) -> bool:
	for code: String in state.foes:
		if ArmySystem.realm_of(repo, code, state) != kingdom or ArmySystem.living_count(repo, state, code) <= 0:
			continue
		var province := LedgerLinks.province_now(repo, state, {"regiment_code": code})
		if province != "" and MapObjects.province_is_players(repo, state, province):
			return true
	return false
