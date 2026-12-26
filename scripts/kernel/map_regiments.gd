class_name MapRegiments
extends RefCounted
## A regiment's card, as the map shows it. Read only.


## A regiment's fact card, painted in the 2D style:
## its piece's painting over the card, and its facts as icons — each arm it
## musters, the whole host under arms, and where it is quartered, and, for
## the player's own regiment with a state, its terrain, morale, wounded,
## supplies, training and strength (ArmySystem).
static func army_card(repo: DataRepository, code: String, state: GameState = null) -> FactCard.Army:
	# a ghost's piece: what the crown knows
	if code.begins_with(Sighting.GHOST_CODE):
		return Sight.ghost_card(repo, state, code.trim_prefix(Sighting.GHOST_CODE))
	var r: Unit = Units.row(repo, code, state)
	if r == null:
		return null
	var company := Companies.of_unit(repo, state, code)
	var label: Variant = company.named() if company != null else r.label
	var kingdom := r.kingdom_code
	var naval := r.is_naval
	var province := ArmyTerrain.province_of(repo, state, r)
	var total := ArmySystem.headcount(repo, r)
	var card := FactCard.Army.new("army", code, label, kingdom, r.label)
	card.subtitle = Msg.make("card.army.fleet_of" if naval else "card.army.regiment_of", {"kingdom": kingdom})
	card.piece = Units.piece_of(repo, r)
	card.ask = Msg.make("card.ask.army_state", {"name": label})
	# Only a regiment Intel.level calls "full" — the player's own, and any
	# regiment under dev mode (DevMode.on) — gets its arms told apart at a glance; everything else
	# reads the honest headcount word instead, everywhere the total would
	# otherwise show, not just the per-arm muster below.
	var reg_known := Intel.level(repo, state, MapTarget.regiment(code))
	var pending_report := KnownStrength.awaits_report(repo, state, code)
	if pending_report: reg_known = "general"
	var total_text: Variant = Msg.make("card.army.awaiting_report") if pending_report else str(total) if reg_known == "full" else Intel.magnitude(repo, total)
	if reg_known == "full":
		# one row an arm, when there is more than one (one arm is the title's
		# and the painting's, and its men the Under arms row)
		var arms := 0
		for unit: String in repo.arms:
			if r.men(unit) > 0:
				arms += 1
		for unit: String in repo.arms:
			var n := r.men(unit)
			if n <= 0 or arms < 2:
				continue
			var icon_row: ResourceName = repo.resource_icons.get(unit)
			var unit_label: Variant = icon_row.named() if icon_row != null else unit.capitalize()
			card.stats.append(FactCard.Stat.new(unit, Msg.grouped(n), Msg.make("card.tip.named", {"name": unit_label, "value": Msg.grouped(n)})))
	else:
		card.stats.append(FactCard.Stat.new("army_total", total_text, Msg.make("card.tip.headcount", {"value": total_text}), "headcount"))
	# Only a viewer who knows the regiment "full" reads its state (a foe's
	# state exists, and is the fog's to keep: the exact men, the morale, the
	# stores and the rest stay behind the words).
	var st: Regiment = Units.record_or_start(repo, state, code) if state != null and reg_known == "full" else null
	# the dead and the deserted are no longer under arms (the pack's headcount
	# is immutable; the fit and the wounded are the personnel ledger's)
	var under := ArmySystem.living_count(repo, state, code)
	if st == null:
		card.stats.append(FactCard.Stat.new("army", total_text, Msg.make("card.tip.under_arms", {"value": total_text}), "under_arms"))
	else:
		var wounded := ArmySystem.wounded_count(repo, state, code)
		card.stats.append(FactCard.Stat.new("army", Msg.grouped(under) if wounded == 0 else Msg.make("card.army.wounded_short", {"men": Msg.grouped(under), "wounded": Msg.grouped(wounded)}),
			Msg.make("card.tip.under_arms_wounded", {"men": Msg.grouped(under), "wounded": Msg.grouped(wounded)}), "under_arms"))
	card.say("under_arms", str(under) if reg_known == "full" and st != null else total_text)
	if province != "":
		var where := repo.province_label(province)
		card.stats.append(FactCard.Stat.new("manor_province", where, Msg.make("card.tip.quartered_in", {"province": province}), "quartered_in"))
		card.say("quartered_in", where)
	# the crown's own regiment's standing order for a fight ("Stance" is the
	# realms' diplomatic word, so this is the BATTLE stance)
	var stance: Variant = BattleSystem.stance_words(repo, state, code) if reg_known == "full" else ""
	if not Msg.is_blank(stance):
		card.say("battle_stance", stance)
	# a foe: when the crown saw it, or what last told of it (Sighting)
	var sighted: Variant = Sight.card_line(repo, state, code)
	if not Msg.is_blank(sighted):
		card.say("sighted", sighted)
	if st != null:
		# The ground, the height and the supply tier are the ground the
		# regiment is on NOW, not the one the pack quartered it on: a column
		# three days down the road fights on what it has reached.
		var ground: Variant = ArmyTerrain.terrain_label(repo, r, state)
		card.stats.append(FactCard.Stat.new("army_terrain", ground, Msg.make("card.tip.quartered_on", {"ground_lower": ground})))
		var metres := ArmyTerrain.elevation_of(repo, r, state)
		var tier := ArmyTerrain.height_tier(repo, r, state)
		var mult := float(tier.supply_permille) / 1000.0
		@warning_ignore("integer_division")  # whole percent from per-mille
		# the metres alone; the supply multiplier is the tooltip's (no ×1.0 on the card)
		card.stats.append(FactCard.Stat.new("army_height", "%s m" % Msg.grouped(metres),
			Msg.make("card.tip.height", {
				"metres": metres, "tier_lower": ArmyTerrain.word(tier.tier), "times": "%.1f" % mult,
				"pct": int(repo.bal("army_height_bonus_permille_per_100m")) / 10,
				"cap": int(repo.bal("army_height_bonus_cap_permille")) / 10})))
		var use := ArmyStores.supply_use(repo, r, state)
		if state != null and state.regiments.has(code) and not naval:
			var road := SupplyRoad.of(repo, state, code)
			var from := road.town if road != null and repo.burgs.has(road.town) else ""
			var refill: Variant = SupplyLines.refill_words(repo, state, code)
			var ln := SupplyLines.line(state, code)
			var text: Variant = Msg.make("card.supply.own")
			var broken := false   # the card writes it in its warning ink
			var tip: Variant = Msg.make("card.supply.none_tip") if Msg.is_blank(refill) \
				else Msg.make("card.supply.none_tip_refill", {"refill": refill})
			match road.state if road != null else "":
				SupplyLines.ORDERED:
					text = Msg.make("card.supply.ordered")
					tip = Msg.make("card.supply.ordered_tip", {"town": from})
				SupplyLines.RIDING:
					var days := maxi(ln.ready_day - state.absolute_day(), 0)
					text = Msg.make("card.supply.riding", {"n": days})
					tip = Msg.make("card.supply.riding_tip", {"town": from, "n": days})
				SupplyLines.FLOWING:
					var fee := SupplyLines.gold_words(SupplyLines.day_fee_milli(repo, state, code, road.town,
						road.rate, road.length_km))
					@warning_ignore("integer_division")
					var lost := road.loss_permille / 10
					text = Msg.make("card.supply.from", {"town": from})   # the rate and the fee are the tooltip's (no 1.0× on the card)
					tip = Msg.make("card.supply.flowing_tip", {
						"town": from, "times": "%.1f" % (float(road.rate) / 1000.0), "fee": fee, "km": road.length_km, "lost": lost})
				SupplyLines.FRONT:
					# broken: its town now lies ahead of the column
					text = SupplyLines.words("front_card", {}, "label")
					tip = SupplyLines.front_words(repo, state, code)
					broken = true
				SupplyLines.CUT:
					text = Msg.make("card.supply.cut")
					broken = true
					tip = Msg.make("card.supply.cut_tip", {"town": from, "kingdom": ln.cut_by})
			var supply := FactCard.Stat.new("army_supply_line", text, tip)
			supply.warns = broken
			card.stats.append(supply)
		if naval:
			card.stats.append(FactCard.Stat.new("army_morale", Msg.make("card.of_hundred", {"count": st.morale}), Msg.make("card.tip.morale", {"morale": st.morale})))
		else:
			# the stores' band (data/army/army_morale_bands.csv) is what morale is heading by
			var band := ArmyStores.morale_band(repo, ArmyStores.supply_score(repo, st.supplies, use))
			card.stats.append(FactCard.Stat.new("army_morale", Msg.make("card.of_hundred", {"count": st.morale}),
				Msg.make("army.card.morale_tip", {"morale": st.morale, "band": band})))
		var back := ArmySystem.wound_recovery(repo, ArmySystem.wounded_count(repo, state, code))
		if ArmySystem.wounded_count(repo, state, code) > 0:   # nothing to say while all are fit
			card.stats.append(FactCard.Stat.new("army_wounded", Msg.make("card.army.a_month", {"count": Msg.grouped(back)}),
				Msg.make("card.tip.wound_return", {"count": back})))
		var in_hand := mini(ArmyStores.days_in_hand(st.supplies, use), 999)
		var carry := ArmyStores.carry_of(repo, st)
		var held := Msg.grouped(st.supplies)
		var living: Variant = ""
		for row: Dictionary in WarFolio.conduct_rows(repo, state, code):
			card.tell(row["label"], row["text"])
			if Msg.is_message(row["text"]) and Msg.is_ok(living):
				living = row["text"]
		# how long they last, in days; the store itself is the tooltip's (no "(≈ 20 days)")
		var supplies_tip := {"held": held, "in_hand": in_hand, "carry": carry, "low": int(repo.bal("army_supply_low_days"))}
		if st.provisions.forage != "" and not Msg.is_ok(living):
			supplies_tip["living"] = living
		if use <= 0:
			card.stats.append(FactCard.Stat.new("army_supply", Msg.make("card.army.unmanned"),
				Msg.make("army.card.supplies_tip_unmanned", {"held": held})))
		else:
			card.stats.append(FactCard.Stat.new("army_supply", Msg.make("card.army.in_hand", {"n": in_hand}),
				Msg.make("army.card.supplies_tip_living" if supplies_tip.has("living") else "army.card.supplies_tip", supplies_tip)))
		var drill: Variant = ArmySystem.training_grade(repo, st.training)
		card.stats.append(FactCard.Stat.new("army_training", drill, Msg.make("card.tip.training", {"what": drill})))
		var might: Dictionary = ArmySystem.strength_grade(repo, state, code)
		card.stats.append(FactCard.Stat.new("army_strength", might, Msg.make("card.tip.strength", {"what": might})))
		var km := ArmyRoute.speed_km_per_day(repo, state, code)
		var marching := ArmyRoute.order_of(repo, state, code) == ArmySystem.ORDER_MARCH
		if CourierSystem.riding_march(state, code) != null:
			marching = true   # its march order is on the road: the arrival counts the courier too
		if marching:
			var days := MarchForecast.days_to_arrival(repo, state, code)
			card.stats.append(FactCard.Stat.new("army_march", Msg.make("card.army.days_out", {"n": days}),
				Msg.make("card.tip.arrives", {"n": days, "km": "%.1f" % km, "ground_lower": ArmyTerrain.ground_word(repo, state, r)})))
		else:
			card.stats.append(FactCard.Stat.new("army_march", Msg.make("card.army.km_day", {"km": roundi(km)}),
				Msg.make("card.tip.march", {"km": "%.1f" % km, "ground_lower": ArmyTerrain.ground_word(repo, state, r)})))
		# the base pace above is weather-free; the weather is its own line
		var wx := Weather.at(repo, state, Units.position_of(repo, state, r), state.absolute_day())
		# the word alone; its tooltip says what it does to the roads (no ×0.85 on the card)
		card.stats.append(FactCard.Stat.new("army_weather", Weather.label_of(repo, wx),
			Msg.make("card.tip.weather_here", {"what": Weather.describe_kind(repo, wx)})))
	__say_house(card, repo, state)
	if state != null:
		card.group = ArmyGroups.summary(repo, state, ArmyGroups.group_of(state, code))
	return card


## Whose a land regiment of the player's realm is (ECONOMY_SYSTEM.md §5.1), the
## first of its stats: the crown's own, or a house's, which leads to the house's
## page and brings the summons of this regiment. Nothing for any other regiment.
static func __say_house(card: FactCard.Army, repo: DataRepository, state: GameState) -> void:
	var code := card.code
	if state == null or not state.regiments.has(code) or Units.is_foe(state, code) \
			or Units.is_naval(repo, code, state) \
			or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm"):
		return
	var company := Companies.of_unit(repo, state, code)
	if company != null:
		__say_company(card, repo, company, state)
		return
	var family := HouseMen.house_of(repo, state, code)
	if family == MapManors.crown(state):
		card.stats.push_front(FactCard.Stat.new("army_house", Msg.make("card.the_crown"), Msg.make("card.tip.army_crown"), "army_house"))
		return
	var held := FactCard.Stat.new("army_house", Msg.make("card.house", {"house": family}),
		Msg.make("card.tip.army_house", {"house": family}), "army_house")
	held.leads_to = MapCards.house_page(repo, state, family)
	card.stats.push_front(held)
	var summon := OrderOffer.make(CourierOrder.Summons.ACTION, {"house": family, "regiments": [code]}, Msg.make("card.order.summon"))
	ActionSystem.check_offers([summon], repo, state)
	card.actions.append(summon)


## A hired company: its name for whose it is, what it costs a month, and the order that sends it away.
static func __say_company(card: FactCard.Army, repo: DataRepository, company: CompanyRule, state: GameState) -> void:
	var month: ArmyPay.Upkeep = ArmyPay.month_of_each(repo, state).get(card.code)
	card.stats.push_front(FactCard.Stat.new("army_house",
		Msg.make("card.army.for_hire", {"gold": Msg.grouped(month.here if month != null else 0)}), Msg.make("card.tip.army_company"), "army_house"))
	var farewell := Companies.farewell(repo, state, card.code)
	if farewell != null:
		ActionSystem.check_offers([farewell], repo, state)
		card.actions.append(farewell)
