class_name MapRegiments
extends RefCounted
## The regiments as the map shows them: a realm's regiments, a regiment's
## size, equipment, personnel and chief arm, its piece, the grouping of pieces
## and the army card. Read only.

## --- Regiments (user request 2026-09-10) -------------------------------
## The military layer draws the realm's own regiments where the pack puts
## them. The counts per arm live in data/maps/<id>/military/regiments.csv;
## these read them so the map and the MILITARY panel agree on every number.

## Every unit of a kingdom (ArmySystem.roster), in code order.
static func regiments_of(repo: DataRepository, kingdom_code: String, state: GameState = null) -> Array:
	var out: Array = []
	var all := ArmySystem.roster(repo, state)
	var codes := all.keys()
	codes.sort()
	for c: String in codes:
		if String(all[c]["kingdom_code"]) == kingdom_code:
			out.append(all[c])
	return out

## Compatibility name: a regiment's size is persons, never equipment elements.
static func regiment_size(repo: DataRepository, regiment: Dictionary) -> float:
	return float(regiment_personnel(repo, regiment))


static func regiment_equipment_count(repo: DataRepository, regiment: Dictionary) -> int:
	var total := 0
	for arm: String in repo.world_table("military", "unit_types"):
		total += int(float(regiment.get(arm, 0)))
	return total


static func regiment_personnel(repo: DataRepository, regiment: Dictionary) -> int:
	return MilitaryRoster.personnel_capacity(repo, regiment)


## The arm a regiment is mostly made of — what its map marker wears. Ties go
## to the earlier arm in unit_types, so the choice is data-ordered.
static func regiment_arm(repo: DataRepository, regiment: Dictionary) -> String:
	var assigned := String(regiment.get("organization_arm", ""))
	if repo.world_table("military", "unit_types").has(assigned):
		return assigned
	var best := ""
	var most := -1.0
	for unit: String in repo.world_table("military", "unit_types"):
		var n := float(regiment.get(unit, 0))
		if n > most:
			most = n
			best = unit
	return best

## The painted piece a regiment is drawn with, whose painting heads its card
## (data/screens/map3d/army_art.csv): the fleet for a naval regiment, the
## royal piece for the crown's household (the roster's `is_royal`), else its
## chief arm.
static func army_piece(repo: DataRepository, regiment: Dictionary) -> String:
	if String(regiment.get("is_naval", "0")) == "1":
		return "fleet"
	if String(regiment.get("is_royal", "0")) == "1":
		return "royal"
	return regiment_arm(repo, regiment)

## A whole number with its thousands grouped: 1240 → "1,240", -5000 → "-5,000".
static func grouped(n: int) -> String:
	var digits := str(absi(n))
	var out := ""
	while digits.length() > 3:
		out = "," + digits.substr(digits.length() - 3) + out
		digits = digits.substr(0, digits.length() - 3)
	return ("-" if n < 0 else "") + digits + out

## A regiment's fact card ("军队的 card info 还是 2D 彩绘风格"):
## its piece's painting over the card, and its facts as icons — each arm it
## musters, the whole host under arms, and where it is quartered, and, for
## the player's own regiment with a state, its terrain, morale, wounded,
## supplies, training and strength (ArmySystem).
static func army_card(repo: DataRepository, code: String, state: GameState = null) -> Dictionary:
	# a ghost's piece (spec 2026-10-10-player-sight-and-ghosts): what the crown knows
	if code.begins_with(Sighting.GHOST_CODE):
		return Sighting.ghost_card(repo, state, code.trim_prefix(Sighting.GHOST_CODE))
	var r: Dictionary = Units.row(repo, code, state)
	if r.is_empty():
		return {}
	var label := String(r["label"])
	var kingdom := String(r["kingdom_code"])
	var naval := String(r.get("is_naval", "0")) == "1"
	var province := ArmyTerrain.province_of(repo, state, r)
	var total := ArmySystem.headcount(repo, r)
	var piece := army_piece(repo, r)
	var stats: Array = []
	# Only a regiment Intel.level calls "full" — the player's own for now,
	# and (once dev mode is wired to Intel.dev_all, task 7) any regiment
	# under dev mode — gets its arms told apart at a glance; everything else
	# reads the honest headcount word instead, everywhere the total would
	# otherwise show, not just the per-arm muster below.
	var reg_known := Intel.level(repo, state, {"kind": "regiment", "code": code})
	var pending_report := BattlePresentation.awaits_report(repo, state, code)
	if pending_report: reg_known = "general"
	var total_text: Variant = Msg.make("card.army.awaiting_report") if pending_report else str(total) if reg_known == "full" else Intel.magnitude(repo, total)
	if reg_known == "full":
		# one row an arm, when there is more than one (one arm is the title's
		# and the painting's, and its men the Under arms row: critic 2026-11-27)
		var arms := 0
		for unit: String in repo.world_table("military", "unit_types"):
			if int(float(r.get(unit, 0))) > 0:
				arms += 1
		for unit: String in repo.world_table("military", "unit_types"):
			var n := int(float(r.get(unit, 0)))
			if n <= 0 or arms < 2:
				continue
			var icon_row: Dictionary = repo.resource_icons.get(unit, {})
			var unit_label: Variant = DataRepository.authored(icon_row, "label") if not icon_row.is_empty() else unit.capitalize()
			stats.append(MapCards.stat_row(unit, grouped(n), Msg.make("card.tip.named", {"name": unit_label, "value": grouped(n)})))
	else:
		stats.append(MapCards.stat_row("army_total", total_text, Msg.make("card.tip.headcount", {"value": total_text}), "", "headcount"))
	# Only a viewer who knows the regiment "full" reads its state (a foe's
	# state exists, and is the fog's to keep: the exact men, the morale, the
	# stores and the rest stay behind the words).
	var st := Units.record_or_start(repo, state, code) if state != null and reg_known == "full" else {}
	# the dead and the deserted are no longer under arms (the pack's headcount
	# is immutable; ArmySystem.fit_heads' own count of them)
	var under := ArmySystem.living_count(repo, state, code)
	if st.is_empty():
		stats.append(MapCards.stat_row("army", total_text, Msg.make("card.tip.under_arms", {"value": total_text}), "", "under_arms"))
	else:
		var wounded := ArmySystem.wounded_count(repo, state, code)
		stats.append(MapCards.stat_row("army", grouped(under) if wounded == 0 else Msg.make("card.army.wounded_short", {"men": grouped(under), "wounded": grouped(wounded)}),
			Msg.make("card.tip.under_arms_wounded", {"men": grouped(under), "wounded": grouped(wounded)}), "", "under_arms"))
	var fields: Array = [["under_arms", str(under) if reg_known == "full" and not st.is_empty() else total_text]]
	if province != "":
		var where := MapObjects.label_in(repo.provinces, province)
		stats.append(MapCards.stat_row("manor_province", where, Msg.make("card.tip.quartered_in", {"province": province}), "", "quartered_in"))
		fields.append(["quartered_in", where])
	# the crown's own regiment's standing order for a fight ("Stance" is the
	# realms' diplomatic word, so this is the BATTLE stance)
	var stance: Variant = BattleSystem.stance_words(repo, state, code) if reg_known == "full" else ""
	if not Msg.is_blank(stance):
		fields.append(["battle_stance", stance])
	# a foe: when the crown saw it, or what last told of it (Sighting)
	var sighted: Variant = Sighting.card_line(repo, state, code)
	if not Msg.is_blank(sighted):
		fields.append(["sighted", sighted])
	if not st.is_empty():
		# The ground, the height and the supply tier are the ground the
		# regiment is on NOW, not the one the pack quartered it on: a column
		# three days down the road fights on what it has reached.
		var ground: Variant = ArmyTerrain.terrain_label(repo, r, state)
		stats.append(MapCards.stat_row("army_terrain", ground, Msg.make("card.tip.quartered_on", {"ground_lower": ground})))
		var metres := ArmyTerrain.elevation_of(repo, r, state)
		var tier := ArmyTerrain.height_tier(repo, r, state)
		var mult := float(int(tier["supply_permille"])) / 1000.0
		@warning_ignore("integer_division")  # whole percent from per-mille
		# the metres alone; the supply multiplier is the tooltip's (AR-4: no ×1.0 on the card)
		stats.append(MapCards.stat_row("army_height", "%s m" % grouped(metres),
			Msg.make("card.tip.height", {
				"metres": metres, "tier_lower": ArmyTerrain.word(String(tier["tier"])), "times": "%.1f" % mult,
				"pct": int(repo.bal("army_height_bonus_permille_per_100m")) / 10,
				"cap": int(repo.bal("army_height_bonus_cap_permille")) / 10})))
		var use := ArmyStores.supply_use(repo, r, state)
		if state != null and state.regiments.has(code) and not naval:
			var line := SupplySystem.line_of(repo, state, code)
			var from := String(line["town"]) if repo.burgs.has(String(line["town"])) else ""
			var refill: Variant = SupplyLines.refill_words(repo, state, code)
			var ln := SupplyLines.line(state, code)
			var text: Variant = Msg.make("card.supply.own")
			var tone := ""   # "warn": the card writes it in CardWarn (a broken or cut line)
			var tip: Variant = Msg.make("card.supply.none_tip") if Msg.is_blank(refill) \
				else Msg.make("card.supply.none_tip_refill", {"refill": refill})
			match String(line["state"]):
				SupplyLines.ORDERED:
					text = Msg.make("card.supply.ordered")
					tip = Msg.make("card.supply.ordered_tip", {"town": from})
				SupplyLines.RIDING:
					var days := maxi(int(ln["ready_day"]) - state.absolute_day(), 0)
					text = Msg.make("card.supply.riding", {"n": days})
					tip = Msg.make("card.supply.riding_tip", {"town": from, "n": days})
				SupplyLines.FLOWING:
					var fee := SupplyLines.gold_words(SupplyLines.day_fee_milli(repo, state, code, String(line["town"]),
						int(line["rate"]), int(line["length_km"])))
					@warning_ignore("integer_division")
					var lost := int(line["loss_permille"]) / 10
					text = Msg.make("card.supply.from", {"town": from})   # the rate and the fee are the tooltip's (AR-4: no 1.0× on the card)
					tip = Msg.make("card.supply.flowing_tip", {
						"town": from, "times": "%.1f" % (float(int(line["rate"])) / 1000.0), "fee": fee, "km": int(line["length_km"]), "lost": lost})
				SupplyLines.FRONT:
					# broken: its town now lies ahead of the column (ruling 20 kept daily)
					text = SupplyLines.words("front_card", {}, "label")
					tip = SupplyLines.front_words(repo, state, code)
					tone = "warn"
				SupplyLines.CUT:
					text = Msg.make("card.supply.cut")
					tone = "warn"
					tip = Msg.make("card.supply.cut_tip", {"town": from, "kingdom": String(ln["cut_by"])})
			stats.append(MapCards.stat_row("army_supply_line", text, tip, tone))
		if naval:
			stats.append(MapCards.stat_row("army_morale", Msg.make("card.of_hundred", {"count": int(st["morale"])}), Msg.make("card.tip.morale", {"morale": int(st["morale"])})))
		else:
			# the stores' band (data/army/army_morale_bands.csv) is what morale is heading by
			var band := ArmyStores.morale_band(repo, ArmyStores.supply_score(repo, int(st["supplies"]), use))
			stats.append(MapCards.stat_row("army_morale", Msg.make("card.of_hundred", {"count": int(st["morale"])}),
				Msg.make("army.card.morale_tip", {"morale": int(st["morale"]), "band": band})))
		var back := ArmySystem.wound_recovery(repo, ArmySystem.wounded_count(repo, state, code))
		if ArmySystem.wounded_count(repo, state, code) > 0:   # nothing to say while all are fit
			stats.append(MapCards.stat_row("army_wounded", Msg.make("card.army.a_month", {"count": grouped(back)}),
				Msg.make("card.tip.wound_return", {"count": back})))
		var in_hand := mini(ArmyStores.days_in_hand(int(st["supplies"]), use), 999)
		var carry := ArmyStores.carry_of(repo, st)
		var held := grouped(int(st["supplies"]))
		var living: Variant = ""
		for row: Dictionary in WarFolio.conduct_rows(repo, state, code):
			fields.append([row["label"], row["text"]])
			if Msg.is_message(row["text"]) and Msg.is_ok(living):
				living = row["text"]
		# how long they last, in days; the store itself is the tooltip's (AR-4: no "(≈ 20 days)")
		var supplies_tip := {"held": held, "in_hand": in_hand, "carry": carry, "low": int(repo.bal("army_supply_low_days"))}
		if String(st.get("forage", "")) != "" and not Msg.is_ok(living):
			supplies_tip["living"] = living
		stats.append(MapCards.stat_row("army_supply", Msg.make("card.army.in_hand", {"n": in_hand}),
			Msg.make("army.card.supplies_tip_living" if supplies_tip.has("living") else "army.card.supplies_tip", supplies_tip)))
		var drill: Variant = ArmySystem.training_grade(repo, int(st["training"]))
		stats.append(MapCards.stat_row("army_training", drill, Msg.make("card.tip.training", {"what": drill})))
		var might: Dictionary = ArmySystem.strength_grade(repo, state, code)
		stats.append(MapCards.stat_row("army_strength", might, Msg.make("card.tip.strength", {"what": might})))
		var km := ArmyRoute.speed_km_per_day(repo, state, code)
		var marching := ArmyRoute.order_of(repo, state, code) == ArmySystem.ORDER_MARCH
		var riding := CourierSystem.pending_for(state, code)
		if String(CourierSystem.march_order(riding).get("action_code", "")) == "ARMY_MARCH":
			marching = true   # its march order is on the road: the arrival counts the courier too
		if marching:
			var days := CourierSystem.days_to_arrival(repo, state, code)
			stats.append(MapCards.stat_row("army_march", Msg.make("card.army.days_out", {"n": days}),
				Msg.make("card.tip.arrives", {"n": days, "km": "%.1f" % km, "ground": ArmyTerrain.ground_word(repo, state, r)})))
		else:
			stats.append(MapCards.stat_row("army_march", Msg.make("card.army.km_day", {"km": roundi(km)}),
				Msg.make("card.tip.march", {"km": "%.1f" % km, "ground": ArmyTerrain.ground_word(repo, state, r)})))
		# the base pace above is weather-free; the weather is its own line
		# (spec 2026-09-27-courier-core §1)
		var wx := Weather.at(repo, state, ArmyRoute.position_of(repo, state, r), state.absolute_day())
		# the word alone; its tooltip says what it does to the roads (no ×0.85 on the card)
		stats.append(MapCards.stat_row("army_weather", Weather.label_of(repo, wx),
			Msg.make("card.tip.weather_here", {"what": Weather.describe_kind(repo, wx)})))
	var house := __house_row(repo, state, code)
	if not house.is_empty():
		stats.push_front(house["stat"])
	return {
		"kind": "army", "code": code, "title": label,
		"subtitle": Msg.make("card.army.fleet_of" if naval else "card.army.regiment_of", {"kingdom": kingdom}),
		"kingdom_code": kingdom, "initial": label.substr(0, 1), "piece": piece,
		"stats": stats, "rates": [], "fields": fields, "features": [], "production": [],
		"actions": house.get("actions", []), "links": house.get("links", {}),
		"known": "army", "center": ArmyRoute.position_of(repo, state, r),
		"ask": Msg.make("card.ask.army_state", {"name": label}),
		# its army, a selection group (spec 2026-11-27-army-groups): {} for none
		"group": ArmyGroups.summary(repo, state, ArmyGroups.group_of(state, code)) if state != null else {},
	}


## Whose a land regiment of the player's realm is, for its card
## (ECONOMY_SYSTEM.md §5.1): {stat: the row `army_house`, links: its house's
## page, actions: the summons of this regiment from its house, validated}; the
## crown's own has the row alone. {} for any other regiment.
static func __house_row(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	if state == null or not state.regiments.has(code) or ArmySystem.is_foe(state, code) \
			or String(Units.row(repo, code, state).get("is_naval", "0")) == "1" \
			or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm"):
		return {}
	var family := HouseLevies.house_of(repo, state, code)
	if family == MapManors.crown(state):
		return {"stat": MapCards.stat_row("army_house", Msg.make("card.the_crown"), Msg.make("card.tip.army_crown"),
			"", "army_house")}
	var action := {"action_code": HouseSummons.ACTION, "params": {"house": family, "regiments": [code]},
		"label": Msg.make("card.order.summon")}
	action["error"] = ActionSystem.new(repo).validate(ActionRequest.make(HouseSummons.ACTION, action["params"].duplicate(true)), state)
	return {"stat": MapCards.stat_row("army_house", Msg.make("card.house", {"house": family}),
			Msg.make("card.tip.army_house", {"house": family}), "", "army_house"),
		"links": MapCards.house_links(repo, state, {"army_house": family}), "actions": [action]}
