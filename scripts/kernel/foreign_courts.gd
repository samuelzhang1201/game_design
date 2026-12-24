class_name ForeignCourts
extends RefCounted
## Each foreign realm's standing toward the crown (docs/design/ECONOMY_SYSTEM.md
## §7): GameState.realms, kingdom -> {standing, band, host_day, gifts, tribute,
## tribute_row, log}. tribute is {gold, months_left} or {} for none;
## tribute_row is {paid, last_tick}: the months of tribute paid in full in a
## row and the tick of the last of them (-1 for none), which outlive the
## tribute's term until a month passes without a full payment. The standing
## is -100..100; the band is the stance the screens show, a row of
## repo.standing_bands, or a treaty (a pack stance that is no band), which
## never changes. host_day is the absolute day the realm's host last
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
			"gifts": [], "tribute": {}, "tribute_row": {"paid": 0, "last_tick": -1}, "log": []}

## The realm's standing, -100..100; 0 for a kingdom without a record.
static func standing(state: GameState, kingdom: String) -> int:
	return int((state.realms.get(kingdom, {}) as Dictionary).get("standing", 0))

## The band the realm shows, as stored; "" for a kingdom without a record.
static func band(state: GameState, kingdom: String) -> String:
	return String((state.realms.get(kingdom, {}) as Dictionary).get("band", ""))

## Moves the realm's standing by delta, within ±100, and logs it with its
## reason; while the realm is locked a rise applies nothing, and a move that
## applies nothing logs nothing. Then the band follows (__reband). Returns the
## delta that applied: 0 for a kingdom without a record.
static func move(repo: DataRepository, state: GameState, kingdom: String, delta: int,
		reason: Dictionary) -> int:
	if not state.realms.has(kingdom):
		return 0
	var r: Dictionary = state.realms[kingdom]
	if delta > 0 and locked(repo, state, kingdom):
		delta = 0
	var was := int(r["standing"])
	r["standing"] = clampi(was + delta, -100, 100)
	var applied := int(r["standing"]) - was
	if applied == 0:
		return 0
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

## The day's border (§7): a foreign realm whose host stands in the player's
## realm falls to standing_host_cross on the first such day (no lock running),
## and every such day restarts its lock: host_day is today.
static func step_day(repo: DataRepository, state: GameState) -> void:
	var today := state.absolute_day()
	var kingdoms: Array = state.realms.keys()
	kingdoms.sort()
	for kingdom: String in kingdoms:
		if not __host_in_realm(repo, state, kingdom):
			continue
		var r: Dictionary = state.realms[kingdom]
		var host_day := int(r["host_day"])
		if host_day < 0 or today >= host_day + int(repo.bal("standing_lock_days")):
			move(repo, state, kingdom, int(repo.bal("standing_host_cross")) - int(r["standing"]),
				Msg.make("realm.reason.host_crossed", {"kingdom": kingdom}))
		r["host_day"] = today

## A foreign realm's month of crown income, whole gold: its people (urban and
## rural) × its poll tax × foreign_income_per_head_milli / 1000, floored once.
static func month_income(repo: DataRepository, state: GameState, kingdom: String) -> int:
	var base := "economy.kingdoms.%s." % kingdom
	var people := int(WorldLedger.value_of(repo, state, base + "urban_population")) \
		+ int(WorldLedger.value_of(repo, state, base + "rural_population"))
	var poll := float(WorldLedger.value_of(repo, state, base + "poll_tax"))
	return int(floorf(float(people) * poll * repo.bal("foreign_income_per_head_milli") / 1000.0))

## The month abroad, per kingdom in code order: an open trade route raises the
## standing by standing_trade_open up to standing_trade_cap; then the tribute
## is paid (__pay_tribute); then a hostile realm with money to spare plots
## (__plot); then the treasury moves foreign_treasury_refill_permille of the
## way toward foreign_treasury_months of its month_income, the step cut to
## whole gold toward zero. Returns the crown treasury's lines (the tribute),
## for the month's report.
static func settle_month(repo: DataRepository, state: GameState) -> Array[Change.OfMetric]:
	var lines: Array[Change.OfMetric] = []
	var open: Dictionary = {}
	for route: Dictionary in MarketSystem.routes(repo, state):
		if bool(route["open"]):
			open[String(route["kingdom"])] = true
	var cap := int(repo.bal("standing_trade_cap"))
	var kingdoms: Array = state.realms.keys()
	kingdoms.sort()
	for kingdom: String in kingdoms:
		var standing_now := standing(state, kingdom)
		if open.has(kingdom) and standing_now < cap:
			move(repo, state, kingdom, mini(int(repo.bal("standing_trade_open")), cap - standing_now),
				Msg.make("realm.reason.trade_open", {"kingdom": kingdom}))
		__pay_tribute(repo, state, kingdom, lines)
		__plot(repo, state, kingdom)
		__refill(repo, state, kingdom)
	return lines

## The kingdom's toll on the crown's trade, per mille of the full toll: its
## band's toll_permille; a treaty, or a kingdom without a record, reads Neutral.
static func toll_permille(repo: DataRepository, state: GameState, kingdom: String) -> int:
	var row := __band_row(repo, band(state, kingdom))
	if row.is_empty():
		row = __band_row(repo, "Neutral")
	return int(row["toll_permille"])

## The worth in standing of a gift of gold: gold x gift_points_per_month over
## the realm's month_income, at most gift_points_max (a realm with no income
## takes the most), cut by gift_repeat_cut_permille for each gift it took in
## the last year, never below nothing; floored once at each division.
static func gift_worth(repo: DataRepository, state: GameState, kingdom: String, gold: int) -> int:
	var income := month_income(repo, state, kingdom)
	var cap := int(repo.bal("gift_points_max"))
	@warning_ignore("integer_division")
	var points := cap if income <= 0 else mini(gold * int(repo.bal("gift_points_per_month")) / income, cap)
	var keep := maxi(1000 - int(repo.bal("gift_repeat_cut_permille")) * __gifts_in_last_year(state, kingdom), 0)
	@warning_ignore("integer_division")
	return points * keep / 1000

## Why a gift of gold to the kingdom cannot be sent, Msg.ok() when it can.
static func gift_refusal(_repo: DataRepository, state: GameState, kingdom: String, gold: Variant) -> Dictionary:
	if not state.realms.has(kingdom):
		return Msg.make("order.refused.no_such_realm", {"kingdom": kingdom})
	var have := BattleOrders.available_gold(state)
	if not ArmySplit.is_whole_count(gold) or int(gold) <= 0 or int(gold) > have:
		return Msg.make("order.refused.bad_gold", {"gold": maxi(have, 0)})
	return Msg.ok()

## The gift arrives: the gold enters the realm's treasury, the realm keeps the
## tick, and its standing moves by gift_worth. The crown's treasury line is the
## order's own. Returns the points that applied.
static func gift(repo: DataRepository, state: GameState, kingdom: String, gold: int) -> int:
	var points := gift_worth(repo, state, kingdom, gold)
	var why := Msg.make("realm.reason.gift", {"kingdom": kingdom, "gold": gold})
	WorldLedger.apply(repo, state, "economy.kingdoms.%s.treasury" % kingdom, float(gold), why, "realm:" + kingdom)
	var r: Dictionary = state.realms[kingdom]
	var ticks: Array = (r["gifts"] as Array).filter(func(t: Variant) -> bool:
		return state.tick - int(t) < Calendar.TICKS_PER_YEAR)
	ticks.append(state.tick)
	r["gifts"] = ticks
	return move(repo, state, kingdom, points, why)

## Why a tribute cannot be set, Msg.ok() when it can: gold is whole and not
## below zero, months at least one while gold is above zero; gold 0 ends a
## tribute, so it needs one to end.
static func tribute_refusal(_repo: DataRepository, state: GameState, kingdom: String, gold: Variant, months: Variant) -> Dictionary:
	if not state.realms.has(kingdom):
		return Msg.make("order.refused.no_such_realm", {"kingdom": kingdom})
	if not ArmySplit.is_whole_count(gold):
		return Msg.make("order.refused.bad_tribute", {"kingdom": kingdom})
	if int(gold) == 0:
		if (state.realms[kingdom]["tribute"] as Dictionary).is_empty():
			return Msg.make("order.refused.no_tribute", {"kingdom": kingdom})
		return Msg.ok()
	if not ArmySplit.is_whole_count(months) or int(months) < 1:
		return Msg.make("order.refused.bad_tribute", {"kingdom": kingdom})
	return Msg.ok()

## Sets the realm's tribute: gold a month for months; gold 0 ends it. The
## tribute_row is left as it is: the next settled month decides it.
static func set_tribute(_repo: DataRepository, state: GameState, kingdom: String, gold: int, months: int) -> void:
	state.realms[kingdom]["tribute"] = {} if gold <= 0 \
		else {"gold": gold, "months_left": months}

## The month's tribute (§8: the last payment of the month, after the men's
## pay): the treasury pays what it holds of it, never below zero, into the
## realm's treasury. Paid in full, the tribute_row grows and keeps the tick,
## the standing rises by tribute_standing and legitimacy moves by
## tribute_legitimacy; short, or with no tribute set, the row breaks, and a
## shortfall is not owed. At the end of its months the tribute ends; the row
## stays. The treasury's line is kept in `lines`, for the month's report.
static func __pay_tribute(repo: DataRepository, state: GameState, kingdom: String, lines: Array[Change.OfMetric]) -> void:
	var r: Dictionary = state.realms[kingdom]
	var t: Dictionary = r["tribute"]
	if t.is_empty():
		r["tribute_row"] = {"paid": 0, "last_tick": tribute_row(state, kingdom)["last_tick"]}
		return
	var gold := int(t["gold"])
	var paid := mini(gold, maxi(int(state.metrics.get("treasury", 0.0)), 0))
	var why := Msg.make("realm.reason.tribute", {"kingdom": kingdom})
	if paid > 0:
		var line := WorldLedger.apply(repo, state, "metrics.treasury", -float(paid), why, "realm:" + kingdom)
		lines.append(Change.OfMetric.new("treasury", line.delta, why))
		WorldLedger.apply(repo, state, "economy.kingdoms.%s.treasury" % kingdom, float(paid), why, "realm:" + kingdom)
	if paid == gold:
		r["tribute_row"] = {"paid": int(tribute_row(state, kingdom)["paid"]) + 1, "last_tick": state.tick}
		move(repo, state, kingdom, int(repo.bal("tribute_standing")), why)
		WorldLedger.apply(repo, state, "metrics.legitimacy", repo.bal("tribute_legitimacy"), why, "realm:" + kingdom)
	else:
		r["tribute_row"] = {"paid": 0, "last_tick": tribute_row(state, kingdom)["last_tick"]}
	t["months_left"] = int(t["months_left"]) - 1
	if int(t["months_left"]) <= 0:
		r["tribute"] = {}

## Why the host stays home on its appear_day, "" when it comes:
## "road_closed" when its row's stays_if_flag is a story flag that is set;
## "tribute" when it is a reserve and its realm's tribute_row reaches
## tribute_keeps_reserve_months with its last full payment in the month
## settled last before the host's appear_day (no month boundary between
## them). The main host and the foray always come.
static func keeps_home(repo: DataRepository, state: GameState, host_code: String) -> String:
	var row := EnemyAi.row_of(repo, state, host_code)
	var flag := String(row.get("stays_if_flag", ""))
	if flag != "" and flag in state.event_state["flags"]:
		return "road_closed"
	if String(row.get("role", "")) != EnemyAi.ROLE_RESERVE:
		return ""
	var row_now := tribute_row(state, __realm_of_host(repo, state, host_code))
	@warning_ignore("integer_division")
	var settled_before := (maxi(int(row.get("appear_day", 1)), 1) - 1) / Calendar.DAYS_PER_TICK
	if int(row_now["paid"]) >= int(repo.bal("tribute_keeps_reserve_months")) \
			and int(row_now["last_tick"]) == settled_before:
		return "tribute"
	return ""

## The realm's run of tribute paid in full: {paid, last_tick}; {0, -1} for a
## realm without one.
static func tribute_row(state: GameState, kingdom: String) -> Dictionary:
	var row: Dictionary = (state.realms.get(kingdom, {}) as Dictionary).get("tribute_row", {})
	return {"paid": int(row.get("paid", 0)), "last_tick": int(row.get("last_tick", -1))}

## What a tribute to the kingdom buys against its hosts, said before the king
## pays: for a realm with a reserve host not yet come to its camp, or still
## assembled there, not yet kept home and before its appear_day, the first such
## host (by appear_day, then code)
## whose closed road does not already keep it home gives
## realm.tribute.keeps_reserve (its crossing date and the months it takes), or
## realm.tribute.too_late when fewer months settle before that day than the
## tribute_row still needs; when the road keeps every one home,
## realm.tribute.road_already_closed. Msg.ok() for a realm with no such host.
static func tribute_buys(repo: DataRepository, state: GameState, kingdom: String) -> Dictionary:
	var first := {}
	var any := false
	var today := state.absolute_day()
	var rows := repo.raid_hosts.duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["host_code"]) < String(b["host_code"]))
	for row: Dictionary in rows:
		var code := String(row["host_code"])
		if String(row["role"]) != EnemyAi.ROLE_RESERVE or today >= int(row["appear_day"]):
			continue
		if state.ai_hosts.has(code):
			var mind: Dictionary = state.ai_hosts[code]
			if String(mind["mode"]) != EnemyAi.MODE_ASSEMBLE or mind.has("kept_home"):
				continue
		elif today >= int(row["camp_day"]):
			continue
		var units := EnemyAi.host_units(repo, state, row)
		if units.is_empty() or ArmySystem.realm_of(repo, String(units[0]), state) != kingdom:
			continue
		any = true
		if keeps_home(repo, state, code) == "road_closed":
			continue
		if first.is_empty() or int(row["appear_day"]) < int(first["appear_day"]):
			first = row
	if not any:
		return Msg.ok()
	if first.is_empty():
		return Msg.make("realm.tribute.road_already_closed", {"kingdom": kingdom})
	var date := Calendar.date_of_day(int(first["appear_day"]))
	if __months_left(state, int(first["appear_day"])) < __months_needed(repo, state, kingdom):
		return Msg.make("realm.tribute.too_late", {"kingdom": kingdom, "date": date})
	return Msg.make("realm.tribute.keeps_reserve", {"kingdom": kingdom,
		"date": date, "n": int(repo.bal("tribute_keeps_reserve_months"))})

## The months still to settle before `appear_day`, this month's included.
static func __months_left(state: GameState, appear_day: int) -> int:
	@warning_ignore("integer_division")
	var settled_before := (maxi(appear_day, 1) - 1) / Calendar.DAYS_PER_TICK
	return settled_before - state.tick + 1

## The months of tribute in full the realm's row still needs to keep a reserve
## home: tribute_keeps_reserve_months less a row that runs to last month.
static func __months_needed(repo: DataRepository, state: GameState, kingdom: String) -> int:
	var row := tribute_row(state, kingdom)
	var running := int(row["paid"]) if int(row["last_tick"]) == state.tick - 1 else 0
	return int(repo.bal("tribute_keeps_reserve_months")) - running

## The kingdom a host's columns serve, "" for a host with none.
static func __realm_of_host(repo: DataRepository, state: GameState, host_code: String) -> String:
	var codes := EnemyAi.regiments_of(state, host_code)
	return "" if codes.is_empty() else ArmySystem.realm_of(repo, String(codes[0]), state)

## A plot (§7): a Rival or Enemy realm whose treasury holds more than
## plot_spare_months of its month_income pays plot_permille of the excess,
## floored, to the house of the realm with the lowest regard (ties to the lower
## family name), its memory moved by plot_memory (HouseContract.paid_by_plot).
## `found` says whether the spymaster (plot_find_skill of intrigue) learns it,
## in which case a letter names payer and paid.
static func __plot(repo: DataRepository, state: GameState, kingdom: String) -> void:
	if not band(state, kingdom) in ["Rival", "Enemy"]:
		return
	var path := "economy.kingdoms.%s.treasury" % kingdom
	var line := int(repo.bal("plot_spare_months")) * month_income(repo, state, kingdom)
	@warning_ignore("integer_division")
	var gold := (int(WorldLedger.value_of(repo, state, path)) - line) * int(repo.bal("plot_permille")) / 1000
	var families := HouseContract.houses(repo, state)
	if gold <= 0 or families.is_empty():
		return
	var regards := HouseContract.regards(repo, state, families)
	var family: String = families[0]
	for f: String in families:
		if int(regards[f]) < int(regards[family]):
			family = f
	var why := Msg.make("house.reason.plot", {"kingdom": kingdom, "gold": gold})
	WorldLedger.apply(repo, state, path, -float(gold), why, "realm:" + kingdom)
	var spy: String = String(state.council.get("spymaster", ""))
	var found: bool = state.characters.has(spy) \
		and int(state.characters[spy].skills.get("sk_intrigue", 0)) >= int(repo.bal("plot_find_skill"))
	HouseContract.paid_by_plot(repo, state, family, gold, int(repo.bal("plot_memory")), why, found)
	if found:
		MissiveLog.add(repo, state, MissiveWriter.plot_found(repo, state, kingdom, family, gold))

static func __gifts_in_last_year(state: GameState, kingdom: String) -> int:
	var ticks: Array = (state.realms.get(kingdom, {}) as Dictionary).get("gifts", [])
	return ticks.filter(func(t: Variant) -> bool: return state.tick - int(t) < Calendar.TICKS_PER_YEAR).size()

static func __refill(repo: DataRepository, state: GameState, kingdom: String) -> void:
	var path := "economy.kingdoms.%s.treasury" % kingdom
	var target := int(repo.bal("foreign_treasury_months")) * month_income(repo, state, kingdom)
	var gap := float(target) - float(WorldLedger.value_of(repo, state, path))
	var step := int(gap * repo.bal("foreign_treasury_refill_permille") / 1000.0)
	if step != 0:
		WorldLedger.apply(repo, state, path, float(step),
			Msg.make("realm.reason.treasury_refill", {"kingdom": kingdom}), "realm:" + kingdom)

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
