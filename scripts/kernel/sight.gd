class_name Sight
extends RefCounted
## What the crown SEES of the enemy, what its marching columns SCOUT, and the ghosts (Sighting) it
## keeps of what it last knew. A foe unit is SEEN while it stands within player_sight_km of a land
## unit of the crown's with men under arms or of a town the crown holds (seen_foes): the map draws it
## then, at its true place. Pure: whole metres, squared distances in whole numbers, no random
## number; never a foe's exact men (an estimate, `about`).

## The sight's reach in whole metres (player_sight_km).
static func sight_m(repo: DataRepository) -> int:
	return int(round(repo.bal("player_sight_km") * 1000.0))


## A unit's men under arms (ArmySystem.living_count: fit and wounded), 0 for no such unit.
static func men_of(repo: DataRepository, state: GameState, unit: String) -> int:
	var reg := Units.row(repo, unit, state)
	if reg == null:
		return 0
	return ArmySystem.living_count(repo, state, unit)


## The points the crown sees from, whole metres: each land unit of the
## player's realm with men under arms (code order; a fleet sees nothing), then
## each town the crown holds (TownStores.realm_towns, an occupied one not:
## ArmySeats.holds).
static func viewers_m(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	var realm := repo.resolve_realm("player_realm")
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c: Variant in codes:
		var unit := String(c)
		var reg := Units.row(repo, unit, state)
		if reg == null or reg.kingdom_code != realm or reg.is_naval:
			continue
		if men_of(repo, state, unit) <= 0:
			continue
		var e: Regiment = state.regiments[unit]
		out.append(e.at())
	for t: String in TownStores.realm_towns(repo, state):
		if ArmySeats.holds(repo, state, realm, t):
			out.append(MapManors.town_point_m(repo, t))
	return out


## What the crown sees from as it stands when this is made (`of`): the points of viewers_m, each
## player_sight_km round it (inclusive), and the scouting sectors of its marching units (`sectors`).
## Whoever asks of many places on one day makes one and asks it.
class View:
	extends RefCounted
	var reach_m := 0
	var points: Array = []
	var fans: Array = []

	static func of(repo: DataRepository, state: GameState) -> View:
		var out := View.new()
		out.reach_m = Sight.sight_m(repo)
		out.points = Sight.viewers_m(repo, state)
		out.fans = Sight.sectors(repo, state)
		return out

	## Whether the crown sees the place `at`, whole metres.
	func sees(at: Vector2i) -> bool:
		return points.any(func(from: Vector2i) -> bool: return MapCoords.within_m(at, from, reach_m)) \
			or fans.any(func(fan: Dictionary) -> bool: return Sight.in_sector(at, fan))


## The enemy's units, in code order: the foes with men under arms. The one list the letters, the
## crown's sight and the contacts go by. A regiment of a realm at war with the crown that stands at
## its place enters it once the crown sees that place (meet).
static func living_foes(repo: DataRepository, state: GameState) -> Array:
	var out := state.foes.keys().filter(func(c: String) -> bool: return men_of(repo, state, c) > 0)
	out.sort()
	return out


## The foe units the crown SEES now, in code order: the living_foes in its `View`.
static func seen_foes(repo: DataRepository, state: GameState) -> Array:
	if state == null or state.foes.is_empty():
		return []
	var view := View.of(repo, state)
	return living_foes(repo, state).filter(func(c: String) -> bool: return view.sees(state.foes[c].at()))


## The land regiments standing at their places, of the realms at war with the crown (RealmFeuds),
## that the crown sees there are met: each comes into `foes` as its town's garrison
## (TownMilitia.rouse), the seat's or the camp's. Asked after a march and before the contacts
## (TickEngine). Returns their codes, in code order.
static func meet(repo: DataRepository, state: GameState) -> Array:
	var crown := repo.resolve_realm("player_realm")
	var feuds := RealmFeuds.new(repo)
	var view: View = null   # made for the first who could be met
	var met: Array = []
	for code: String in state.army_roster:
		var row: Unit = state.army_roster[code]
		if row.is_naval or state.foes.has(code) or state.regiments.has(code) or not feuds.at_war(crown, row.kingdom_code) \
				or men_of(repo, state, code) <= 0:
			continue
		if view == null:
			view = View.of(repo, state)
		if view.sees(Units.at_m(repo, state, code)):
			met.append(code)
	met.sort()
	for code: String in met:
		var seat: Variant = state.town_seat.find_key(code)
		TownMilitia.rouse(repo, state, code, String(seat) if seat != null else state.army_roster[code].camp_town)
	return met


## --- Scouting ----------

## The sector a crown land unit scouts as it marches: {r_m (whole metres), arc_deg
## (the whole sweep)} (ArmRule) by its chief arm (a royal
## unit reads its own); {} for any unit that scouts none — a standing one, one
## with no man under arms, a fleet, a foe, a unit of another realm.
static func scout_shape(repo: DataRepository, state: GameState, unit: String) -> Dictionary:
	if state == null or not state.regiments.has(unit) \
			or state.regiments[unit].order != ArmySystem.ORDER_MARCH:
		return {}
	var reg := Units.row(repo, unit, state)
	if reg == null or reg.kingdom_code != repo.resolve_realm("player_realm") \
			or reg.is_naval or men_of(repo, state, unit) <= 0:
		return {}
	var rule: ArmRule = repo.arm_rules.get(Units.arm_of(repo, reg))
	if rule == null or rule.scout_km <= 0 or rule.arc_deg <= 0:
		return {}
	return {"r_m": rule.scout_km * 1000, "arc_deg": rule.arc_deg}


## The sectors the crown's marching units sweep now, in code order: {code, at
## (whole metres), heading (a unit vector, ArmyRoute.heading_of), r_m, arc_deg}.
## A column with no heading (it stands on its end) sweeps none.
static func sectors(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	if state == null:
		return out
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c: Variant in codes:
		var unit := String(c)
		var shape := scout_shape(repo, state, unit)
		if shape.is_empty():
			continue
		var heading := ArmyRoute.heading_of(repo, state, unit)
		if heading == Vector2.ZERO:
			continue
		var e: Regiment = state.regiments[unit]
		out.append({"code": unit, "at": e.at(), "heading": heading,
			"r_m": int(shape["r_m"]), "arc_deg": int(shape["arc_deg"])})
	return out


## Whether `p` (whole metres) lies in the sector `fan` (one of `sectors`): within
## its radius and within half its arc either side of its heading, both
## inclusive; the apex itself is in it.
static func in_sector(p: Vector2i, fan: Dictionary) -> bool:
	var d: Vector2i = p - (fan["at"] as Vector2i)
	var r := int(fan["r_m"])
	var d2 := d.x * d.x + d.y * d.y
	if d2 > r * r:
		return false
	if d2 == 0:
		return true
	var way := Vector2(d).normalized()
	var half := deg_to_rad(float(fan["arc_deg"]) / 2.0)
	return way.dot(fan["heading"] as Vector2) >= cos(half) - 1.0e-9


## The crown's land units with men under arms: [{code, at}] in code order.
static func crown_units(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	var realm := repo.resolve_realm("player_realm")
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c: Variant in codes:
		var unit := String(c)
		var reg := Units.row(repo, unit, state)
		if reg == null or reg.kingdom_code != realm or reg.is_naval:
			continue
		if men_of(repo, state, unit) <= 0:
			continue
		var e: Regiment = state.regiments[unit]
		out.append({"code": unit, "at": e.at()})
	return out


## The foe units in CONTACT — within battle_contact_km of a land unit of the
## crown's with men, marching or standing — each with the first (code order)
## unit of ours that has it so: {foe code -> our unit's code}, foe code order.
static func contacts(repo: DataRepository, state: GameState) -> Dictionary:
	var out: Dictionary = {}
	var reach := int(round(repo.bal("battle_contact_km") * 1000.0))
	var mine := crown_units(repo, state)
	for unit: String in living_foes(repo, state):
		var at := state.foes[unit].at()
		for u: Dictionary in mine:
			var d: Vector2i = at - (u["at"] as Vector2i)
			if d.x * d.x + d.y * d.y <= reach * reach:
				out[unit] = String(u["code"])
				break
	return out


## The foe units inside a marching unit's sector, not in contact: {foe code -> the
## first (code order) unit whose sector holds it}.
static func scouted(repo: DataRepository, state: GameState, in_contact: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var fans := sectors(repo, state)
	for unit: String in living_foes(repo, state):
		if in_contact.has(unit):
			continue
		var at := state.foes[unit].at()
		for fan: Dictionary in fans:
			if in_sector(at, fan):
				out[unit] = String(fan["code"])
				break
	return out


## The day's scouting, once a day after the hosts have moved and before the
## battles (TickEngine): a foe in CONTACT of a crown land unit gets a
## contact letter (kind `contact`, the truth column) unless one was sent within
## scout_report_gap_days or it is in a battle, whose letters tell of it; a foe in a marching unit's SECTOR but not in contact a
## scout letter (kind `scout`, credible) on the same footing. The day of the last
## sight is kept fresh while it lasts, so a foe in view all along is written of
## once, an episode. A foe in contact counts as scouted too (a scout letter is not
## owed after a contact one); a foe gone or with no man under arms is dropped
## from `GameState.scout_log`. At most one
## letter of each kind a day, a fact per newly reported foe, in foe code order.
## No random number.
static func scout_day(repo: DataRepository, state: GameState) -> void:
	if state == null:
		return
	var today := state.absolute_day()
	var gap := int(repo.bal("scout_report_gap_days"))
	var foes := living_foes(repo, state)
	for unit: String in state.scout_log.keys():
		if not unit in foes:
			state.scout_log.erase(unit)
	var touching := contacts(repo, state)
	var sighted := scouted(repo, state, touching)
	var contact_rows: Array = []
	var scout_rows: Array = []
	for unit: String in foes:
		if touching.has(unit):
			var seen_on := ScoutedOn.edit_of(state, unit)
			if Battle.of(state, unit) != null:
				pass   # the battle's own letters tell of it
			elif ScoutedOn.is_long_ago(seen_on.contact, today, gap):
				contact_rows.append({"foe": unit, "unit": String(touching[unit])})
			seen_on.touched(today)      # kept fresh while it lasts: one letter an episode
		elif sighted.has(unit):
			var seen_on := ScoutedOn.edit_of(state, unit)
			if ScoutedOn.is_long_ago(seen_on.scout, today, gap):
				scout_rows.append({"foe": unit, "unit": String(sighted[unit])})
			seen_on.sighted(today)
	if not contact_rows.is_empty():
		MissiveLog.add(repo, state, SightLetters.contact_report(repo, state, contact_rows))
	if not scout_rows.is_empty():
		MissiveLog.add(repo, state, SightLetters.scout_report(repo, state, scout_rows))


## "About how many": the middle of SpySystem.estimate's span for `v` at
## quality `q` and `bias`, rounded to intel_facts.csv foe_troops (half up),
## never under one step for a unit with men; 0 for none. Never `v` itself
## unless the rounding happens to land on it.
@warning_ignore("integer_division")  # whole men
static func about(repo: DataRepository, v: int, q: int, bias: int) -> int:
	if v <= 0:
		return 0
	var r := SpySystem.fact_of(repo, "foe_troops").round_to
	var lh := SpySystem.estimate(repo, v, q, bias, r)
	@warning_ignore("integer_division")
	var mid := (int(lh[0]) + int(lh[1])) / 2
	@warning_ignore("integer_division")
	return maxi(r, (mid + r / 2) / r * r)


## The day's sight, once a day at its end (TickEngine, after the
## battles): the border rumour's host ghost on the rumour's day (at the host's
## assembly point, men unknown; none once a unit of it has a ghost), every SEEN
## unit's ghost refreshed to its place today, then `forget`.
static func update(repo: DataRepository, state: GameState) -> void:
	if state == null:
		return
	var host := rumoured_host(repo, state)
	if host != "" and not _host_has_unit_ghost(state, host):
		var at := HostMind.home_m(repo, state, host)
		Sighting.record(state, Sighting.HOST_KEY + host, Sighting.make(Sighting.KIND_HOST, host, at, state.absolute_day(), Sighting.RUMOUR, 0))
	var q := int(repo.bal("player_sight_estimate_quality"))
	for c: String in seen_foes(repo, state):
		Sighting.record(state, c, Sighting.unit_entry(state, c, Sighting.SEEN, about(repo, men_of(repo, state, c), q, 0)))
	forget(repo, state)


static func _host_has_unit_ghost(state: GameState, host: String) -> bool:
	for g: Sighting in state.sightings.values():
		if g.kind == Sighting.KIND_UNIT and state.foes.has(g.code) and state.foes[g.code].host == host:
			return true
	return false


## A spy's report has come in from `at` (PACK px) at quality `q` and `bias`
## (SpySystem.observe): a ghost for each foe column he counted
## (SpySystem.foe_codes_near) at its TRUE place now, with HIS estimate of its men.
static func on_spy(repo: DataRepository, state: GameState, at: Vector2, q: int, bias: int) -> void:
	for c: String in SpySystem.foe_codes_near(repo, state, at):
		Sighting.record(state, c, Sighting.unit_entry(state, c, Sighting.SPY, about(repo, men_of(repo, state, c), q, bias)))


## Whether a ghost is forgotten: older than ghost_keep_days, a unit no longer in
## the field or with no man under arms (its battles destroyed it), a host the
## campaign no longer has.
static func _gone(repo: DataRepository, state: GameState, g: Sighting) -> bool:
	if state.absolute_day() - g.day > int(repo.bal("ghost_keep_days")):
		return true
	if g.kind == Sighting.KIND_HOST:
		return not state.ai_hosts.has(g.code)
	return not state.foes.has(g.code) or men_of(repo, state, g.code) <= 0


## Drops every ghost `_gone` says is gone.
static func forget(repo: DataRepository, state: GameState) -> void:
	var keys: Array = state.sightings.keys()
	keys.sort()
	for k: Variant in keys:
		if _gone(repo, state, state.sightings[k]):
			state.sightings.erase(k)


## The ghosts to draw, in key order: every one not gone, but none of a unit
## SEEN now (its piece stands there) or of a host one of whose units is seen.
## Each {key, kind, code, x_m, y_m, day, age, source, men, label, line} — data only.
static func ghosts(repo: DataRepository, state: GameState) -> Array:
	var out: Array = []
	if state == null or state.sightings.is_empty():
		return out
	var seen: Dictionary = {}
	var seen_hosts: Dictionary = {}
	for c: String in seen_foes(repo, state):
		seen[c] = true
		seen_hosts[state.foes[c].host] = true
	var keys: Array = state.sightings.keys()
	keys.sort()
	for k: Variant in keys:
		var g: Sighting = state.sightings[k]
		if _gone(repo, state, g) or (g.kind == Sighting.KIND_UNIT and seen.has(g.code)) \
				or (g.kind == Sighting.KIND_HOST and seen_hosts.has(g.code)):
			continue
		out.append({"key": String(k), "kind": g.kind, "code": g.code,
			"x_m": g.x_m, "y_m": g.y_m, "day": g.day,
			"age": state.absolute_day() - g.day, "source": g.source,
			"men": g.men, "label": label_of(repo, state, g), "line": line_of(repo, state, g)})
	return out


## The unit a ghost is pictured by: its own, or a host's first column (code
## order); "" for a host with none.
static func model_unit(state: GameState, of_kind: String, of_code: String) -> String:
	if of_kind != Sighting.KIND_HOST:
		return of_code
	var cols := HostMind.regiments_of(state, of_code)
	return String(cols[0]) if not cols.is_empty() else ""


## A ghost's name: its unit's roster label, or a message ("<raider realm>'s host", "the rebels' host").
static func label_of(repo: DataRepository, state: GameState, g: Sighting) -> Variant:
	if g.kind == Sighting.KIND_HOST:
		return Msg.make(MissiveLog.told_of(state, g.code, "sighting.host"))
	return Units.label_of(repo, g.code, state, g.code)


## The sighting line of a ghost, a message: "Seen today", "Last seen N days
## ago", "Spy report, N days ago", "Rumoured at the border, N days ago", with
## "— about N men" where the men are known (an estimate).
static func line_of(_repo: DataRepository, state: GameState, g: Sighting) -> Dictionary:
	var age := maxi(0, state.absolute_day() - g.day)
	var ago := Msg.make("sighting.ago_today") if age == 0 else Msg.make("sighting.ago", {"n": age})
	var line := Msg.make("sighting.rumour", {"ago": ago})
	match g.source:
		Sighting.SEEN:
			line = Msg.make("sighting.seen_today") if age == 0 else Msg.make("sighting.seen", {"ago": ago})
		Sighting.SPY:
			line = Msg.make("sighting.spy", {"ago": ago})
	if g.men > 0:
		line = Msg.make("sighting.with_men", {"line": line, "men": Msg.num(g.men)})
	return line


## The sighting line on a foe unit's card: "Seen today" (with the seers'
## estimate) while it is SEEN, else its ghost's line (messages), else "".
static func card_line(repo: DataRepository, state: GameState, unit: String) -> Variant:
	if state == null or not Units.is_foe(state, unit):
		return ""
	if unit in seen_foes(repo, state):
		var q := int(repo.bal("player_sight_estimate_quality"))
		return line_of(repo, state, Sighting.unit_entry(state, unit, Sighting.SEEN, about(repo, men_of(repo, state, unit), q, 0)))
	var g: Sighting = state.sightings.get(unit)
	return "" if g == null or _gone(repo, state, g) else line_of(repo, state, g)


## A ghost's card (a pick of Sighting.GHOST_CODE + key): only what the crown knows — the
## name, whose men they are, where they were last known, the sighting line
## and the men as an estimate (or the word for none) — at the GHOST's place,
## never the unit's true one. null for no such ghost.
static func ghost_card(repo: DataRepository, state: GameState, key: String) -> FactCard.Army:
	var g: Sighting = state.sightings.get(key) if state != null else null
	if g == null:
		return null
	var at := MapCoords.metres_to_pack(repo, Vector2i(g.x_m, g.y_m))
	var reg := Units.row(repo, model_unit(state, g.kind, g.code), state)
	var kingdom := reg.kingdom_code if reg != null else repo.resolve_realm("raider_realm")
	var label: Variant = label_of(repo, state, g)
	var kingdom_label := repo.realm_label(kingdom)
	var men_text: Variant = Msg.make("sighting.card.about", {"men": Msg.num(g.men)}) if g.men > 0 else Intel.unclear()
	# a host's name opens with its kingdom's: the initial is the kingdom's then
	var card := FactCard.Army.new("army", Sighting.GHOST_CODE + key, label, kingdom, kingdom_label if label is Dictionary else String(label))
	card.subtitle = Msg.make("sighting.card.host_of" if g.kind == Sighting.KIND_HOST else "sighting.card.regiment_of", {"kingdom_label": repo.realm_named(kingdom)})
	card.piece = Units.piece_of(repo, reg) if reg != null else ""
	card.stats.append(FactCard.Stat.new("army_total", men_text, Msg.make("sighting.card.headcount", {"men_text": men_text}), "headcount"))
	card.say("under_arms", men_text)
	card.say("last_known_near", MapManors.place_label(repo, state, at))
	card.say("sighted", line_of(repo, state, g))
	return card


## The host the border rumour is about TODAY, "" for none: the one that opens a
## wave in raid_rumour_lead_days. Hosts of this campaign (state.ai_hosts; a save
## without hosts hears nothing) that cross within raid_rumour_lead_days of one
## another are one wave, opened by the first to cross (ties to the earlier
## code); a host that has gone home and gathers to come again opens one more (HostMind.sets_out_on). The rumour's letter (EnemyAi.warnings) and its ghost (update) both
## ask this.
static func rumoured_host(repo: DataRepository, state: GameState) -> String:
	var lead := int(repo.bal("raid_rumour_lead_days"))
	var crossing := state.absolute_day() + lead
	var opens := ""
	for h: String in HostMind.host_codes(state):
		var row := HostMind.row_of(repo, state, h)
		if row == null or row.role == RaidHost.ROLE_REBEL:
			continue                     # the rebels cross no border
		var day := HostMind.sets_out_on(repo, state, h)
		if day < crossing and day >= crossing - lead:
			return ""                    # its wave has been told of already
		if day == crossing and opens == "":
			opens = h
	return opens


## The player's land regiments with fit men that this host sees: within
## ai_sight_km of any of its live regiments, in code order (the fog is
## symmetric).
static func seen_by_host(repo: DataRepository, state: GameState, host_code: String) -> Array:
	var eyes: Array = []
	for c: String in ArmySystem.live_regiments(repo, state, host_code):
		eyes.append(Units.at_m(repo, state, c))
	var sight := int(round(repo.bal("ai_sight_km") * 1000.0))
	var out: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c: Variant in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval:
			continue
		if ArmySystem.fit_count(repo, state, code) <= 0:
			continue
		var at := Units.at_m(repo, state, code)
		for e: Vector2i in eyes:
			if MapCoords.within_m(e, at, sight):
				out.append(code)
				break
	return out
