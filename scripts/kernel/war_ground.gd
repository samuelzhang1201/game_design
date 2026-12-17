class_name WarGround
extends RefCounted
## What the ground under the WAR ROOM's pointer means (spec
## 2026-10-07-war-room-scale-hover §4.1): the place, the ground, the town and
## the weather; with a regiment chosen, its defend and attack against open
## plains, its height against where it stands, its pace and the days to get
## there. Read-only; never a foreign force or a foreign garrison.


static func reading(repo: DataRepository, state: GameState, at: Vector2, code: String) -> Dictionary:
	var cell := MapEconomy.cell_at(repo, at)
	var sea := cell < 0 or MapTerrain.is_water(repo.cells[cell])
	var prov := MapManors.province_of(repo, cell, state) if cell >= 0 else ""
	var town := "" if sea else ArmyTerrain.town_at(repo, at)
	var town_holder := ""
	var works := ""
	# the garrison is the unit on the seat; the rest of the camp round the town
	# a count (spec 2026-10-07-army-split-and-ground §4.1) — our own towns only
	var garrison: Array[String] = []
	var camped := 0
	if town != "":
		var b: Dictionary = repo.burgs[town]
		town_holder = MapOwnership.owner_of(repo, state, String(b.get("province_code", "")))
		var feats := String(b.get("features", "")).split("|")
		works = "citadel" if "citadel" in feats else ("walls" if "walls" in feats else "town")
		if town_holder == repo.resolve_realm("player_realm"):
			var seat := ArmyGround.seat_of(repo, state, town)
			if seat != "" and ArmyGround.seated_in(repo, state, seat) == town:
				garrison.append(String(Units.row(repo, seat, state).get("label", seat)))
			for r: Dictionary in MapRegiments.regiments_of(repo, town_holder, state):
				var c := String(r["regiment_code"])
				if c != seat and ArmyGround.camped_by(repo, state, c) == town:
					camped += 1
	var out := {
		"place": Intel.place_label(repo, state, at),
		"holder": MapOwnership.owner_of(repo, state, prov) if prov != "" else "",
		"sea": sea,
		"terrain": "sea" if sea else ArmyTerrain.terrain_at(repo, at),
		"metres": Elevation.metres_of_cell(repo, cell),
		"road": "" if sea else ArmyTerrain.road_at(repo, at),
		"town": town, "works": works, "town_holder": town_holder, "garrison": garrison,
		"camped": camped,
		"weather": Weather.at(repo, state, at, state.absolute_day()) if state != null else Weather.CLEAR,
		"places": _places_near(repo, at),
		"hazards": Hazards.at_point(repo, state, at).filter(func(id: String) -> bool: return Hazards.known(repo, state, id)).map(
			func(id: String) -> Dictionary: return {"id": id, "label": state.hazards[id]["label"],
				"kind": String(state.hazards[id]["kind"]), "months_left": Hazards.months_left(state, id)}) \
			if state != null else [],
		"regiment": {},
	}
	# what the land would feed a column (spec 2026-10-10-foraging-and-desertion §4)
	out["forage"] = {}
	if state != null and not sea and prov != "":
		var kind := Forage.land_kind(repo, state, prov)
		if kind == Forage.HOME:
			out["forage"] = {"kind": kind}
		elif kind != Forage.NONE:
			out["forage"] = {"kind": kind, "province": prov, "word": Forage.word_of(repo, state, prov),
				"day": Forage.day_capacity(repo, state, prov, state.day)}
	# the war economy at the point (spec 2026-10-07-war-room-p3 §1.3): public,
	# save a home works' live month
	out["trade"] = 0 if sea or String(out["road"]) == "" else WarEconomy.trade_at(repo, at)
	out["making"] = WarEconomy.works(repo).get(town, {}) if town != "" else {}
	out["making_live"] = -1
	if not (out["making"] as Dictionary).is_empty() and state != null and town_holder == repo.resolve_realm("player_realm"):
		var town_cell := int(MapEconomy.burg_cells(repo).get(town, -1))
		if town_cell >= 0:
			out["making_live"] = int(ManorEconomy.line_of(repo, state, town_cell, state.tick)["strategic"])
	out["market"] = {}
	var market := WarEconomy.market_of_town(repo, town) if town != "" else ""
	if market != "":
		out["market"] = {"id": market, "label": String(repo.burgs[town].get("label", town)),
			"holder": MarketSystem.kingdom_of_party(repo, state, "market", market) if state != null else "",
			"food_permille": WarEconomy.food_price_permille(repo, market)}
	if code != "":
		out["regiment"] = _for_regiment(repo, state, at, code, out)
	return out


static func _for_regiment(repo: DataRepository, state: GameState, at: Vector2, code: String, g: Dictionary) -> Dictionary:
	var reg := Units.row(repo, code, state)
	var naval := String(reg.get("is_naval", "0")) == "1"
	var out := {"code": code, "label": String(reg.get("label", code)), "ashore": naval and not bool(g["sea"]),
		"afloat": not naval and bool(g["sea"])}   # ARMY_MARCH refuses the sea: no pace, no days
	if bool(out["ashore"]) or bool(out["afloat"]):
		return out
	# the town's works are the seat's alone (§4.1): the unit on it, or one
	# that would take it empty on arrival (§4.3); a camp fights on the field
	var works := ""
	if String(g["town"]) != "" and String(g["town_holder"]) == String(reg.get("kingdom_code", "")):
		var seat := ArmyGround.seat_of(repo, state, String(g["town"]))
		if seat == "" or seat == code:
			works = String(g["works"])
	out["defend"] = _factor(repo, state, code, "defend", String(g["terrain"]), works)
	out["attack"] = _factor(repo, state, code, "attack", String(g["terrain"]), "")
	out["delta_m"] = int(g["metres"]) - ArmyTerrain.elevation_of(repo, reg, state)
	out["height"] = ArmyTerrain.height_factor(repo, int(out["delta_m"]))
	out["ground"] = ArmyTerrain.ground_permille(repo, reg, at, state)
	var step := ArmyRoute.day_march_at(repo, state, code, at)
	out["km_day"] = float(maxi(step, 0)) / 1000.0
	out["days"] = ArmyRoute.march_days_between(repo, state, code, ArmyRoute.position_of(repo, state, reg), at) if step > 0 else 0
	var forage: Dictionary = g.get("forage", {})
	if forage.has("province"):
		@warning_ignore("integer_division")  # whole supplies a day
		out["feeds"] = {"got": int(Forage.shares(repo, state, String(forage["province"]), [code], state.day).get(code, 0)),
			"use": ArmyStores.supply_use(repo, reg, state) / Calendar.DAYS_PER_TICK}
	return out


## Power on this ground over power on open plains with no works, per mille;
## 0 for a regiment with no power.
static func _factor(repo: DataRepository, state: GameState, code: String, stance: String, terrain: String, works: String) -> int:
	var base := ArmyPower.power_on(repo, state, code, stance, "plains", "")
	if base <= 0:
		return 0
	@warning_ignore("integer_division")  # whole per mille
	return ArmyPower.power_on(repo, state, code, stance, terrain, works) * 1000 / base


## The slip's lines, in order. `raking`: the arrow's reading already carries
## the days, so they are left out.
static func lines(repo: DataRepository, r: Dictionary, raking := false) -> Array:
	var out: Array = []
	out.append({"text": r["place"], "kind": "title"})
	if bool(r["sea"]):
		_add(out, Msg.make("war.ground.weather", {"weather": Weather.describe_kind(repo, String(r["weather"]))}))
		_hazard_lines(repo, r, out)
		_place_lines(repo, r, out)
		_regiment_lines(repo, r, raking, out)
		return out
	if String(r["holder"]) != "":
		out.append({"text": String((repo.kingdoms.get(r["holder"], {}) as Dictionary).get("label", r["holder"])), "kind": "sub"})
	_add(out, Msg.make("war.ground.terrain", {"terrain": ArmyTerrain.word(String(r["terrain"])), "metres": Intel.num(int(r["metres"]))}))
	match String(r["road"]):
		"road":
			_add(out, Msg.make("war.ground.road"))
		"trail":
			_add(out, Msg.make("war.ground.trail"))
		_:
			_add(out, Msg.make("war.ground.open", {"km": String.num(repo.bal("army_road_reach_m") / 1000.0, 1)}))
	if String(r["town"]) != "":
		var text := works_words(String(r["works"]), String(r["town"]))
		if String(r["town_holder"]) != "" and String(r["town_holder"]) != repo.resolve_realm("player_realm"):
			text = Msg.make("war.ground.held_by", {"place": text, "kingdom_label": String((repo.kingdoms.get(r["town_holder"], {}) as Dictionary).get("label", r["town_holder"]))})
		_add(out, text)
		var camp := int(r.get("camped", 0))
		if not (r["garrison"] as Array).is_empty():
			_add(out, Msg.make("war.ground.garrison_camped", {"items": r["garrison"], "camped": camp}) if camp > 0 \
				else Msg.make("war.ground.garrison", {"items": r["garrison"]}))
		elif camp > 0:
			_add(out, Msg.make("war.ground.no_garrison_camped", {"camped": camp}))
	_economy_lines(repo, r, out)
	_forage_lines(repo, r, out)
	_add(out, Msg.make("war.ground.weather", {"weather": Weather.describe_kind(repo, String(r["weather"]))}))
	_hazard_lines(repo, r, out)
	_place_lines(repo, r, out)
	_regiment_lines(repo, r, raking, out)
	return out


## Foraging at the point (spec 2026-10-10-foraging-and-desertion §4; each line a
## message, conduct.slip_*): in enemy or grey land the word and the day's yield,
## at home that it is not foraged. With a unit chosen, what it would be fed.
static func _forage_lines(repo: DataRepository, r: Dictionary, out: Array) -> void:
	var f: Dictionary = r.get("forage", {})
	if f.is_empty():
		return
	if String(f["kind"]) == Forage.HOME:
		_add(out, Msg.make("conduct.slip_home"))
		return
	_add(out, Msg.make("conduct.slip_forage", {"word": String(f["word"]), "day": int(f["day"])}))
	var feeds: Dictionary = (r.get("regiment", {}) as Dictionary).get("feeds", {})
	if not feeds.is_empty():
		_add(out, Msg.make("conduct.slip_feeds", {"got": int(feeds["got"]), "use": int(feeds["use"])}))


## A town's works in words: "In the citadel of …", "Behind the walls of …", "In …".
static func works_words(works: String, town: String) -> Dictionary:
	match works:
		"citadel":
			return Msg.make("war.ground.in_citadel", {"town": town})
		"walls":
			return Msg.make("war.ground.behind_walls", {"town": town})
	return Msg.make("war.ground.in_town", {"town": town})


## A known hazard at the point: its name, months left and what it does. Its
## label is nested as the hazard holds it.
static func _hazard_lines(repo: DataRepository, r: Dictionary, out: Array) -> void:
	for h: Dictionary in r.get("hazards", []):
		var left := int(h["months_left"])
		if left < 0:
			_add(out, Msg.make("war.ground.hazard", {"hazard": h["label"], "what": hazard_words(repo, String(h["kind"]))}))
		else:
			_add(out, Msg.make("war.ground.hazard_left", {"hazard": h["label"], "n": left, "what": hazard_words(repo, String(h["kind"]))}))


## The war economy at the point (spec 2026-10-07-war-room-p3 §1.3): the trade
## passing on the road, a works' goods (at home with this month's gold), a
## market and its food price against the catalogue.
static func _economy_lines(repo: DataRepository, r: Dictionary, out: Array) -> void:
	if int(r.get("trade", 0)) > 0:
		_add(out, Msg.make("war.ground.trade", {"gold": Intel.num(int(r["trade"]))}))
	var mk: Dictionary = r.get("making", {})
	if not mk.is_empty():
		var parts: Array = []
		for g: Dictionary in (mk["goods"] as Array).slice(0, 3):
			parts.append(WarEconomy.good_label(repo, String(g["good"])).to_lower())   # the pack's units mean nothing to a reader: the gold below says how much
		var p := {"items": parts, "gold": Intel.num(int(mk["gold"])), "live": Intel.num(int(r.get("making_live", -1)))}
		_add(out, Msg.make("war.ground.works_live", p) if int(r.get("making_live", -1)) >= 0 \
			else Msg.make("war.ground.works", p))
	var m: Dictionary = r.get("market", {})
	if not m.is_empty():
		var holder := String(m["holder"])
		var whose: Variant = Msg.make("war.ground.ours") if holder == repo.resolve_realm("player_realm") \
			else String((repo.kingdoms.get(holder, {}) as Dictionary).get("label", holder))
		_add(out, Msg.make("war.ground.market", {"place": String(m["label"]), "whose": whose,
			"times": String.num(float(int(m["food_permille"])) / 1000.0, 2)}))

## A kind's effects in words (data/army/hazard_kinds.csv): a message.
static func hazard_words(repo: DataRepository, kind: String) -> Dictionary:
	var k := Hazards.kind_of(repo, kind)
	var parts: Array = []
	if int(k.get("wounds_permille", 0)) > 0:
		parts.append(Msg.make("war.ground.effect.wounds", {"pct": String.num(float(k["wounds_permille"]) / 10.0, 1)}))
	if int(k.get("morale", 0)) < 0:
		parts.append(Msg.make("war.ground.effect.morale", {"points": -int(k["morale"])}))
	if int(k.get("supply_loss_permille", 0)) > 0:
		@warning_ignore("integer_division")
		parts.append(Msg.make("war.ground.effect.supply", {"pct": int(k["supply_loss_permille"]) / 10}))
	if int(k.get("pace_permille", 1000)) < 1000:
		parts.append(Msg.make("war.ground.effect.pace", {"times": "%.2f" % (float(k["pace_permille"]) / 1000.0)}))
	return Msg.make("words.clauses", {"clauses": parts}) if not parts.is_empty() else Msg.make("war.ground.effect.none")


## The marks the slip names: within war_mark_hover_km, or within a hazard's
## own reach (a pointer inside a brigands' dotted ring names them), nearest
## first, at most war_mark_hover_max.
static func _places_near(repo: DataRepository, at: Vector2) -> Array:
	var hover := repo.bal("war_mark_hover_km")
	var widest := hover
	for t: String in repo.war_mark_hazards:
		widest = maxf(widest, float(repo.war_mark_hazards[t]["reach_km"]))
	var out: Array = []
	for p: Dictionary in WarMarks.near(repo, at, widest, 1 << 20):
		var hz: Dictionary = repo.war_mark_hazards.get(String(p["type"]), {})
		var reach := float(hz["reach_km"]) if not hz.is_empty() else hover
		if float(p["distance_km"]) <= maxf(hover, reach):
			out.append(p)
	return out.slice(0, int(repo.bal("war_mark_hover_max")))


## A mark's legend as the slip shows it: the export's markup stripped, cut at
## a word within war_mark_legend_chars with an ellipsis.
static func legend_of(repo: DataRepository, text: String) -> String:
	var plain := RegEx.create_from_string("<[^>]*>").sub(text, " ", true)
	plain = RegEx.create_from_string("<.*$").sub(plain, "")   # a tag the cut left open
	plain = RegEx.create_from_string("\\s+").sub(plain, " ", true).strip_edges()
	var cap := int(repo.bal("war_mark_legend_chars"))
	if plain.length() <= cap:
		return plain
	var cut := plain.substr(0, cap)
	var space := cut.rfind(" ")
	@warning_ignore("integer_division")  # half the cap, whole
	if space > cap / 2:
		cut = cut.substr(0, space)
	return cut.rstrip(" ,;:—-") + "…"


## The marks near the pointer (spec 2026-10-07-war-room-p2 §1.3): one line
## each, nearest first, a hazard's toll on supply; the nearest one's legend.
static func _place_lines(repo: DataRepository, r: Dictionary, out: Array) -> void:
	var places: Array = r.get("places", [])
	for p: Dictionary in places:
		var hz: Dictionary = repo.war_mark_hazards.get(String(p["type"]), {})
		# a hazard's own words are its toll, on a line of its own (its legend
		# below says what it is); figures and units never broken apart
		var q := {"place": String(p["label"]), "km": roundi(float(p["distance_km"])), "note": p["note"]}
		_add(out, Msg.make("war.ground.mark", q) if not hz.is_empty() and String(p["legend"]) != "" \
			else Msg.make("war.ground.mark_note", q))
		if not hz.is_empty():
			@warning_ignore("integer_division")
			_add(out, Msg.make("war.ground.mark_toll", {"km": int(hz["reach_km"]), "pct": int(hz["permille"]) / 10}))
	if not places.is_empty():
		var legend := legend_of(repo, String(places[0]["legend"]))
		if legend != "":
			out.append({"text": legend, "kind": "sub"})


static func _regiment_lines(_repo: DataRepository, r: Dictionary, raking: bool, out: Array) -> void:
	var g: Dictionary = r["regiment"]
	if g.is_empty():
		return
	out.append({"text": "", "kind": "rule"})
	out.append({"text": Msg.make("war.ground.here", {"regiment": String(g["code"])}), "kind": "rubric"})
	if bool(g["ashore"]):
		_add(out, Msg.make("war.ground.ashore"))
		return
	if bool(g.get("afloat", false)):
		_add(out, Msg.make("war.ground.afloat"))
		return
	_add(out, Msg.make("war.ground.factors", {"defend": "%.2f" % (float(g["defend"]) / 1000.0), "attack": "%.2f" % (float(g["attack"]) / 1000.0)}))
	var d := int(g["delta_m"])
	var h := {"metres": absi(d), "times": "%.2f" % (float(g["height"]) / 1000.0)}
	if d == 0:
		_add(out, Msg.make("war.ground.level"))
	else:
		_add(out, Msg.make("war.ground.above", h) if d > 0 else Msg.make("war.ground.below", h))
	if float(g["km_day"]) <= 0.0:
		_add(out, Msg.make("war.ground.cannot_march"))
		return
	var pace := {"times": "%.2f" % (float(g["ground"]) / 1000.0), "km": roundi(float(g["km_day"])), "n": int(g["days"])}
	_add(out, Msg.make("war.ground.pace", pace) if raking else Msg.make("war.ground.pace_days", pace))


# --- a supposed piece (spec 2026-10-07-war-room-annotations-and-planning-pieces §1.2)

## What the slip says of a supposed piece (WarPlans): the ground under it (as
## `reading`), and in `plan` its men on this ground — heads × its power here
## over its power on open plains with no works, at the ASSUMED training and
## morale (war_plan_training / war_plan_morale, no hidden float); works only in
## a town its side holds. With a crown regiment chosen (`code`), `regiment`
## sets them side by side: ours attacking on its ground, theirs defending,
## each scaled by the height between them — figures, never an odds (the
## battle formula is open). `piece`: {arm, heads, side} and `at` (pack px) or
## x_m / y_m. Read-only.
static func plan_reading(repo: DataRepository, state: GameState, piece: Dictionary, code: String) -> Dictionary:
	var at: Vector2 = piece["at"] if piece.has("at") else WarPlans.at_px(repo, piece)
	var out := reading(repo, state, at, "")
	var arm := String(piece["arm"])
	var heads := int(piece["heads"])
	var side := String(piece["side"])
	var works := String(out["works"]) if String(out["town"]) != "" and side != WarPlans.UNKNOWN \
		and String(out["town_holder"]) == side else ""
	var terrain := String(out["terrain"])
	var defend_f := _plan_factor(repo, arm, heads, "defend", terrain, works)
	var attack_f := _plan_factor(repo, arm, heads, "attack", terrain, "")
	@warning_ignore("integer_division")  # whole men
	var defend := heads * defend_f / 1000
	@warning_ignore("integer_division")  # whole men
	var attack := heads * attack_f / 1000
	out["plan"] = {"arm": arm, "heads": heads, "side": side, "works": works,
		"defend_f": defend_f, "attack_f": attack_f, "defend": defend, "attack": attack}
	out["regiment"] = {}
	if code == "" or bool(out["sea"]):
		return out
	var reg := Units.row(repo, code, state)
	if reg.is_empty() or String(reg.get("is_naval", "0")) == "1":
		return out
	var delta := ArmyTerrain.elevation_of(repo, reg, state) - int(out["metres"])
	var fit := ArmySystem.fit_count(repo, state, code)
	@warning_ignore("integer_division")  # whole men, per-mille factors
	var ours := fit * _factor(repo, state, code, "attack", terrain, "") / 1000 * ArmyTerrain.height_factor(repo, delta) / 1000
	@warning_ignore("integer_division")  # whole men, per-mille height
	var theirs := defend * ArmyTerrain.height_factor(repo, -delta) / 1000
	var step := ArmyRoute.day_march_at(repo, state, code, at)
	out["regiment"] = {"code": code, "label": String(reg.get("label", code)), "delta_m": delta,
		"height": ArmyTerrain.height_factor(repo, delta), "ours": ours, "theirs": theirs,
		"days": ArmyRoute.march_days_between(repo, state, code, ArmyRoute.position_of(repo, state, reg), at) if step > 0 else 0}
	return out


## A supposed host's power on a ground over its power on open plains with no
## works, per mille; 0 for none.
static func _plan_factor(repo: DataRepository, arm: String, heads: int, stance: String, terrain: String, works: String) -> int:
	var t := int(repo.bal("war_plan_training"))
	var m := int(repo.bal("war_plan_morale"))
	var base := ArmyPower.power_of_personnel(repo, {arm: heads}, heads, t, m, stance, "plains", "")
	if base <= 0:
		return 0
	@warning_ignore("integer_division")  # whole per mille
	return ArmyPower.power_of_personnel(repo, {arm: heads}, heads, t, m, stance, terrain, works) * 1000 / base


## The side's name: its kingdom's label, or a message for "Unknown".
static func side_label(repo: DataRepository, side: String) -> Variant:
	if side == WarPlans.UNKNOWN:
		return Msg.make("war.plan.unknown_side")
	return String((repo.kingdoms.get(side, {}) as Dictionary).get("label", side))


## The slip's lines for a supposed piece.
static func plan_lines(repo: DataRepository, r: Dictionary) -> Array:
	var p: Dictionary = r["plan"]
	var out: Array = []
	out.append({"text": Msg.make("war.plan.supposed", {"arm": String(p["arm"])}), "kind": "title"})
	out.append({"text": side_label(repo, String(p["side"])), "kind": "sub"})
	var types: Dictionary = repo.world_table("military", "unit_types")
	var arm_label := String((types.get(String(p["arm"]), {}) as Dictionary).get("label", p["arm"])).to_lower()
	var grade: Variant = ArmySystem.training_grade(repo, int(repo.bal("war_plan_training")))
	_add(out, Msg.make("war.plan.heads", {"heads": Intel.num(int(p["heads"])), "arm_label": arm_label, "grade_lower": grade}))
	var ground := {"terrain": ArmyTerrain.word(String(r["terrain"])), "metres": Intel.num(int(r["metres"]))}
	match String(r["road"]):
		"road":
			_add(out, Msg.make("war.plan.ground_road", ground))
		"trail":
			_add(out, Msg.make("war.plan.ground_trail", ground))
		_:
			_add(out, Msg.make("war.ground.terrain", ground))
	if String(p["works"]) != "":
		_add(out, Msg.make("war.plan.theirs", {"place": works_words(String(p["works"]), String(r["town"]))}))
	_add(out, Msg.make("war.plan.defends", {"men": Intel.num(int(p["defend"])), "times": "%.2f" % (float(p["defend_f"]) / 1000.0), "terrain_lower": ArmyTerrain.word(String(r["terrain"]))}))
	_add(out, Msg.make("war.plan.attacks", {"men": Intel.num(int(p["attack"])), "times": "%.2f" % (float(p["attack_f"]) / 1000.0)}))
	_add(out, Msg.make("war.ground.weather", {"weather": Weather.describe_kind(repo, String(r["weather"]))}))
	var g: Dictionary = r["regiment"]
	if g.is_empty():
		return out
	out.append({"text": "", "kind": "rule"})
	out.append({"text": Msg.make("war.plan.against", {"regiment": String(g["code"])}), "kind": "rubric"})
	var d := int(g["delta_m"])
	var h := {"metres": absi(d), "times": "%.2f" % (float(g["height"]) / 1000.0)}
	if d == 0:
		_add(out, Msg.make("war.plan.level"))
	else:
		_add(out, Msg.make("war.plan.from_above", h) if d > 0 else Msg.make("war.plan.from_below", h))
	_add(out, Msg.make("war.plan.theirs_ours", {"theirs": Intel.num(int(g["theirs"])), "ours": Intel.num(int(g["ours"]))}))
	if int(g["days"]) > 0:
		_add(out, Msg.make("war.plan.march_days", {"n": int(g["days"])}))
	return out


## A slip line: a String, or a message (Msg) the slip words.
static func _add(out: Array, text: Variant) -> void:
	out.append({"text": text, "kind": "line"})
