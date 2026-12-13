# scripts/kernel/war_folio.gd
class_name WarFolio
extends RefCounted
## The WAR ROOM folio's right page and drill tabs (spec
## 2026-10-01-war-room-design §4). Sections are data/screens/war_room/war_folio_sections.csv
## rows, each with a builder here; every figure is gated by Intel (exact for
## the crown's own, so intel P2's blur reaches the folio unchanged). Training
## shows only as its grade word. No history: nothing stores it.

const BUILDERS := ["composition", "arms", "morale", "supply", "ground", "march"]


static func has_builder(key: String) -> bool:
	return key in BUILDERS


static func sections(repo: DataRepository, state: GameState, code: String) -> Array:
	var reg := Units.row(repo, code, state)
	if reg.is_empty():
		return []
	if Intel.level(repo, state, {"kind": "regiment", "code": code}) != "full":
		return [{"key": "composition", "label": _label_of(repo, "composition"),
			"rows": [_row(Msg.make("war.folio.label.under_arms"), Intel.magnitude(repo, ArmySystem.headcount(repo, reg)))]}]
	var out: Array = []
	for s: Dictionary in repo.war_folio_sections:
		var key := String(s["key"])
		var rows: Array = []
		match key:
			"composition":
				rows = _composition(repo, state, code, reg)
			"arms":
				rows = _arms(repo, state, code, reg)
			"morale":
				rows = _morale(repo, state, code, reg)
			"supply":
				rows = _supply(repo, state, code, reg)
			"ground":
				rows = _ground(repo, state, code, reg)
			"march":
				rows = _march(repo, state, code, reg)
			_:
				push_error("war_folio_sections.csv: no builder for " + key)
				continue
		out.append({"key": key, "label": DataRepository.authored(s, "label"), "rows": rows})
	return out


## The DOCKED folio's single page (the book shrinks to the
## room's upper-left): the regiment's name and the rows an officer reads at a
## glance — heads by arm, morale, stores with their days, the line, the ground,
## the order and the pace. {title, rows: [{label, text}]}; gated by Intel like
## sections (a regiment not fully known gives only its headcount word).
static func brief(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var reg := Units.row(repo, code, state)
	if reg.is_empty():
		return {"title": "", "rows": []}
	var title := String(reg.get("label", code))   # a data label
	var heads := ArmySystem.headcount(repo, reg)
	if Intel.level(repo, state, {"kind": "regiment", "code": code}) != "full":
		return {"title": title, "rows": [_row(Msg.make("war.folio.label.under_arms"), Intel.magnitude(repo, heads))]}
	var st := _state_of(repo, state, code, reg)
	var wounded := ArmySystem.wounded_count(repo, state, code)
	var under: Variant = WarRoom.group(ArmySystem.living_count(repo, state, code))
	if wounded > 0:
		under = Msg.make("war.folio.under_fit", {"under": under, "fit": WarRoom.group(ArmySystem.fit_count(repo, state, code))})
	var arms: Array = []
	for a: Dictionary in arms_of(repo, code):
		arms.append(Msg.make("war.folio.arm_heads", {"arm_label": arm_label(repo, String(a["arm"])), "heads": WarRoom.group(int(a["heads"]))}))
	var use := ArmyStores.supply_use(repo, reg, state)
	var supplies := int(st["supplies"])
	var score := ArmyStores.supply_score(repo, supplies, use)
	var stores: Variant = WarRoom.group(supplies)
	if use > 0:
		stores = Msg.make("war.folio.stores_days", {"stores": stores, "n": mini(ArmyStores.days_in_hand(supplies, use), 999)})
	var rows: Array = [_row(Msg.make("war.folio.label.under_arms"), under), _row(Msg.make("war.folio.label.arms"), Msg.make("words.list", {"parts": arms})),
		_row(Msg.make("war.folio.label.morale"), Msg.make("army.folio.morale", {"morale": int(st["morale"]), "band": ArmyStores.morale_band(repo, score)})),
		_row(Msg.make("war.folio.label.supplies"), stores)]
	rows.append_array(conduct_rows(repo, state, code))
	if state.regiments.has(code):
		var line := SupplySystem.line_of(repo, state, code)
		var town := String(line["town"])
		var broken: Variant = SupplyLines.front_words(repo, state, code)   # its town ahead of the column
		if not Msg.is_blank(broken):
			rows.append(_row(Msg.make("war.folio.label.line"), broken))
		else:
			rows.append(_row(Msg.make("war.folio.label.line"), Msg.make("war.folio.no_supply_point") if town == "" else Msg.make("war.folio.line", {
				"line_state": String(line["state"]), "town": town, "km": int(line["length_km"])})))
	rows.append(_row(Msg.make("war.folio.label.ground"), Msg.make("war.folio.ground", {"terrain": ArmyTerrain.terrain_label(repo, reg, state),
		"metres": ArmyTerrain.elevation_of(repo, reg, state)})))
	var order := ArmyRoute.order_of(repo, state, code)
	var shown := order
	# the garrison is the seat's alone (spec 2026-10-07-army-split-and-ground §4.1)
	if order == ArmySystem.ORDER_GARRISON and ArmyGround.seated_in(repo, state, code) == "":
		shown = "camped" if ArmyGround.camped_by(repo, state, code) != "" else "camp"
	var said := order_word(shown)
	if order == ArmySystem.ORDER_MARCH:
		var dest := ArmyRoute.destination_of(repo, state, code)
		var si := WarSheets.sheet_of(repo, dest)
		var days := CourierSystem.days_to_arrival(repo, state, code)
		said = Msg.make("army.folio.march_to", {"order": said, "n": days,
			"grid": WarSheets.grid_ref(repo, WarSheets.series(repo)[si], dest)}) if si >= 0 \
			else Msg.make("army.folio.march", {"order": said, "n": days})
	rows.append(_row(Msg.make("war.folio.label.order"), said))
	@warning_ignore("integer_division")
	var readiness := ArmySystem.bars_of(repo, state, code).x / 10
	rows.append(_row(Msg.make("war.folio.label.pace"), Msg.make("war.folio.pace_ready", {
		"km": "%.1f" % ArmyRoute.speed_km_per_day(repo, state, code), "pct": readiness})))
	return {"title": title, "rows": rows}


## A section's heading: its mirrored cell (a message), the key capitalised
## for a key the table lacks.
static func _label_of(repo: DataRepository, key: String) -> Variant:
	for s: Dictionary in repo.war_folio_sections:
		if String(s["key"]) == key:
			return DataRepository.authored(s, "label")
	return key.capitalize()


## A regiment's state for the page: the stored one, else what it would start
## with (a foreign regiment under DEV MODE has none; ArmySystem.bars_of does the same).
static func _state_of(repo: DataRepository, state: GameState, code: String, reg: Dictionary) -> Dictionary:
	var st := Units.record_or_start(repo, state, code)
	return st if not st.is_empty() else ArmySystem.starting_state(repo, reg)


## The rows foraging and desertion add (spec 2026-10-10-foraging-and-desertion
## §4; labels and words are messages, conduct.*): how the unit is living, and its deserters.
static func conduct_rows(repo: DataRepository, state: GameState, code: String) -> Array:
	var st := Units.record_or_start(repo, state, code)
	var rows: Array = []
	var forage := String(st.get("forage", ""))
	if forage != "":
		rows.append(_row(Msg.make("conduct.row_foraging"),
			Msg.make("conduct.state_law") if forage == "law" else Msg.make("conduct.state_desperate")))
	var deserted := Desertion.total(state, code)
	if deserted > 0:
		rows.append(_row(Msg.make("conduct.row_deserted"), str(deserted)))
	return rows


## A folio row: its label and text, each a String or a message (Msg) the
## screen words with Words.text.
static func _row(label: Variant, text: Variant) -> Dictionary:
	return {"label": label, "text": text}


static func arms_of(repo: DataRepository, code: String) -> Array:
	var reg := Units.row(repo, code)
	var out: Array = []
	for arm: String in repo.world_table("military", "unit_types"):
		var n := int(float(reg.get(arm, 0)))
		if n > 0:
			out.append({"arm": arm, "heads": n})
	return out


## An arm's name: its resource_icons.csv label as the mirrored cell (a message),
## the code capitalised for an arm the table lacks.
static func arm_label(repo: DataRepository, arm: String) -> Variant:
	var row: Dictionary = repo.resource_icons.get(arm, {})
	return DataRepository.authored(row, "label") if not row.is_empty() else arm.capitalize()


static func figures(repo: DataRepository, state: GameState, code: String) -> int:
	var fit := ArmySystem.fit_permille(repo, state, code)
	var best := 1
	for row: Dictionary in repo.army_formations:
		if fit >= int(row["min_fit_permille"]):
			best = int(row["figures"])
	return best


static func _tier_word(n: int) -> Dictionary:
	match n:
		9:
			return Msg.make("war.folio.tier.full")
		6:
			return Msg.make("war.folio.tier.depleted")
	return Msg.make("war.folio.tier.remnants")


static func _composition(repo: DataRepository, state: GameState, code: String, _reg: Dictionary) -> Array:
	# the dead and the deserted are no longer under arms
	var rows: Array = [_row(Msg.make("war.folio.label.under_arms"), WarRoom.group(ArmySystem.living_count(repo, state, code)))]
	for a: Dictionary in arms_of(repo, code):
		rows.append(_row(arm_label(repo, String(a["arm"])), WarRoom.group(int(a["heads"]))))
	var wounded := ArmySystem.wounded_count(repo, state, code)
	rows.append(_row(Msg.make("war.folio.label.fit"), WarRoom.group(ArmySystem.fit_count(repo, state, code))))
	rows.append(_row(Msg.make("war.folio.label.wounded"), WarRoom.group(wounded)))
	var n := figures(repo, state, code)
	rows.append(_row(Msg.make("war.folio.label.formation"), Msg.make("war.folio.formation", {"n": n, "tier": _tier_word(n)})))
	return rows


static func kit_of(repo: DataRepository, arm: String) -> Array:
	return repo.war_equipment.filter(func(r: Dictionary) -> bool: return String(r["arm"]) == arm)


static func _arms(repo: DataRepository, _state: GameState, code: String, _reg: Dictionary) -> Array:
	var rows: Array = []
	var seen: Dictionary = {}   # two arms that share a piece of kit show it once, the first arm's
	for a: Dictionary in arms_of(repo, code):
		var arm := String(a["arm"])
		for k: Dictionary in kit_of(repo, arm):
			if seen.has(String(k["label"])):
				continue
			seen[String(k["label"])] = true
			rows.append(_row(DataRepository.authored(k, "label"), DataRepository.authored(k, "note")))
		var good: Array = []
		var holds: Array = []
		var wary: Array = []
		for m: Dictionary in repo.army_matchups.get(arm, []):
			var vs := Msg.make("war.folio.arm_lower", {"arm_label_lower": arm_label(repo, String(m["vs"]))})
			if int(m["attack"]) > 1000:
				good.append(vs)
			if int(m["defense"]) > 1000:
				holds.append(vs)
			if int(m["defense"]) < 1000:
				wary.append(vs)
		var parts: Array = []
		if not good.is_empty():
			parts.append(Msg.make("war.folio.good_against", {"items": good}))
		if not holds.is_empty():
			parts.append(Msg.make("war.folio.holds_against", {"items": holds}))
		if not wary.is_empty():
			parts.append(Msg.make("war.folio.wary_of", {"items": wary}))
		if not parts.is_empty():
			rows.append(_row(Msg.make("war.folio.label.matchups", {"arm_label": arm_label(repo, arm)}), Msg.make("words.clauses", {"clauses": parts})))
	return rows


static func _morale(repo: DataRepository, state: GameState, code: String, reg: Dictionary) -> Array:
	var st := _state_of(repo, state, code, reg)
	var score := ArmyStores.supply_score(repo, int(st["supplies"]), ArmyStores.supply_use(repo, reg, state))
	var garrison := ArmyGround.seated_in(repo, state, code) != ""
	# the camp laws it follows add their mark (laws spec §4.1), as settle_month does
	var laws := LawEffects.unit_mark(repo, state, code)
	var mark := clampi(ArmyStores.morale_mark(repo, score, garrison) + laws, 0, 100)
	var rows: Array = [_row(Msg.make("war.folio.label.morale"), Msg.make("war.folio.morale_of", {"morale": int(st["morale"])})),
		_row(Msg.make("war.folio.label.heading_for"), Msg.make("army.folio.heading_for", {"mark": mark, "band": ArmyStores.morale_band(repo, score)}))]
	if garrison:
		rows.append(_row(Msg.make("war.folio.label.in_garrison"), "+%d" % int(repo.bal("army_morale_garrison_bonus"))))
	if laws != 0:
		rows.append(_row(Msg.make("war.folio.label.camp_laws"), ("%+d" % laws).replace("-", "−")))
	rows.append(_row(Msg.make("war.folio.label.drift"), Msg.make("war.folio.per_month", {"drift": int(repo.bal("army_morale_drift_per_month"))})))
	return rows


static func _supply(repo: DataRepository, state: GameState, code: String, reg: Dictionary) -> Array:
	var st := _state_of(repo, state, code, reg)
	var use := ArmyStores.supply_use(repo, reg, state)
	var supplies := int(st["supplies"])
	var rows: Array = [
		_row(Msg.make("war.folio.label.in_hand"), Msg.make("war.folio.in_hand", {"supplies": WarRoom.group(supplies),
			"n": mini(ArmyStores.days_in_hand(supplies, use), 999), "carry": ArmyStores.carry_of(repo, st)})),
		_row(Msg.make("war.folio.label.eaten_today"), WarRoom.group(ArmyStores.day_bite(use, state.day)))]
	if state.regiments.has(code):
		var line := SupplySystem.line_of(repo, state, code)
		var refill: Variant = SupplyLines.refill_words(repo, state, code)
		var text: Variant = Msg.make("war.folio.no_supply_point")
		var broken: Variant = SupplyLines.front_words(repo, state, code)   # its town ahead of the column
		if not Msg.is_blank(broken):
			text = broken
		elif String(line["town"]) != "":
			@warning_ignore("integer_division")
			var lost := int(line["loss_permille"]) / 10
			text = Msg.make("war.folio.supply_line", {"line_state": String(line["state"]), "town": String(line["town"]),
				"times": "%.1f" % (float(int(line["rate"])) / 1000.0), "km": int(line["length_km"]), "pct": lost})
			var named: Array = (line.get("hazards", []) as Array).map(func(h: Dictionary) -> Dictionary:
				@warning_ignore("integer_division")
				return Msg.make("war.folio.hazard_toll", {"pct": int(h["permille"]) / 10, "hazard": h["label"]}))
			if not named.is_empty():
				text = Msg.make("war.folio.line_hazards", {"line": text, "items": named})
		if not Msg.is_blank(refill):
			text = Msg.make("words.clauses", {"clauses": [text, refill]})
		rows.append(_row(Msg.make("war.folio.label.line"), text))
	rows.append_array(conduct_rows(repo, state, code))
	var f := Governance.factors(repo, state, "supply_line")
	var gid := String(f["governor"])
	if gid == "":
		rows.append(_row(Msg.make("war.folio.label.governed_by"), Msg.make("war.folio.no_one")))
	else:
		@warning_ignore("integer_division")
		var runs := int(f["efficiency"]) / 10
		rows.append(_row(Msg.make("war.folio.label.governed_by"), Msg.make("war.folio.governor", {
			"character": gid, "pct": runs, "skill": int(f["skill"])})))
	return rows


static func _ground(repo: DataRepository, state: GameState, code: String, reg: Dictionary) -> Array:
	var at := WarRoom.believed_position(repo, state, reg)
	var all := WarSheets.series(repo)
	var si := WarSheets.sheet_of(repo, at)
	var rows: Array = []
	if si >= 0:
		rows.append(_row(Msg.make("war.folio.label.place"), WarSheets.grid_ref(repo, all[si], at)))
	var terrain := ArmyTerrain.terrain_of(repo, reg, state)
	rows.append(_row(Msg.make("war.folio.label.ground"), ArmyTerrain.terrain_label(repo, reg, state)))
	var tier := ArmyTerrain.height_tier(repo, reg, state)
	rows.append(_row(Msg.make("war.folio.label.height"), Msg.make("war.folio.height", {"metres": ArmyTerrain.elevation_of(repo, reg, state), "tier": String(tier["tier"])})))
	rows.append(_row(Msg.make("war.folio.label.supplies_used"), "×%.1f" % (float(int(tier["supply_permille"])) / 1000.0)))
	for a: Dictionary in arms_of(repo, code):
		var t: Dictionary = repo.army_terrain.get("%s|%s" % [terrain, String(a["arm"])], {})
		if not t.is_empty():
			@warning_ignore("integer_division")
			var defends := int(t["defend"]) / 10
			@warning_ignore("integer_division")
			var attacks := int(t["attack"]) / 10
			rows.append(_row(arm_label(repo, String(a["arm"])), Msg.make("war.folio.terrain_fight", {
				"defend": defends, "attack": attacks})))
	rows.append(_row(Msg.make("war.folio.label.weather"), Weather.describe_kind(repo, Weather.at(repo, state, at, state.absolute_day()))))
	return rows


static func _march(repo: DataRepository, state: GameState, code: String, reg: Dictionary) -> Array:
	var st := _state_of(repo, state, code, reg)
	var bars := ArmySystem.bars_of(repo, state, code)
	var score := ArmyStores.supply_score(repo, int(st["supplies"]), ArmyStores.supply_use(repo, reg, state))
	@warning_ignore("integer_division")
	var readiness := bars.x / 10
	@warning_ignore("integer_division")
	var supplies_pct := clampi(score, 0, 1000) / 10
	var grade := ArmySystem.training_grade(repo, int(st["training"]))
	# the four parts of readiness (ArmySystem.readiness_permille): the arm is
	# always whole; training stays hidden, its grade word only (spec §4)
	var rows: Array = [_row(Msg.make("war.folio.label.pace"), Msg.make("war.folio.km_day", {"km": "%.1f" % ArmyRoute.speed_km_per_day(repo, state, code)})),
		_row(Msg.make("war.folio.label.ground_pace"), ArmyTerrain.ground_word(repo, state, reg)),
		_row(Msg.make("war.folio.label.readiness"), "%d%%" % readiness),
		_row(Msg.make("war.folio.label.readiness_parts"), Msg.make("war.folio.readiness_parts", {
			"supplies": supplies_pct, "morale": clampi(int(st["morale"]), 0, 100), "grade": grade})),
		_row(Msg.make("war.folio.label.readiness_weights"), Msg.make("war.folio.readiness_weights", {
			"arm": int(repo.bal("army_speed_w_arm")), "supplies": int(repo.bal("army_speed_w_supply")),
			"morale": int(repo.bal("army_speed_w_morale")), "training": int(repo.bal("army_speed_w_training"))})),
		_row(Msg.make("war.folio.label.supplies_score"), "%d%%" % supplies_pct),
		_row(Msg.make("war.folio.label.training"), grade)]
	var order := ArmyRoute.order_of(repo, state, code)
	# a standing unit: the garrison is the seat's alone, the rest are camped
	# round its town or in the field (spec 2026-10-07-army-split-and-ground §4.1)
	var shown := order
	if order == ArmySystem.ORDER_GARRISON and ArmyGround.seated_in(repo, state, code) == "":
		shown = "camped" if ArmyGround.camped_by(repo, state, code) != "" else "camp"
	rows.append(_row(Msg.make("war.folio.label.order"), order_word(shown)))
	var stance: Variant = BattleSystem.stance_words(repo, state, code)
	if not Msg.is_blank(stance):
		rows.append(_row(Msg.make("war.folio.label.battle_stance"), stance))
	if order == ArmySystem.ORDER_MARCH:
		var dest := ArmyRoute.destination_of(repo, state, code)
		var si := WarSheets.sheet_of(repo, dest)
		if si >= 0:
			rows.append(_row(Msg.make("war.folio.label.bound_for"), WarSheets.grid_ref(repo, WarSheets.series(repo)[si], dest)))
		var days := CourierSystem.days_to_arrival(repo, state, code)
		rows.append(_row(Msg.make("war.folio.label.arrives"), Msg.make("war.folio.in_days", {"n": days})))
	return rows


## The folio's word for a standing order (ArmySystem.ORDER_*, or the
## garrison's "camp" / "camped"): a message, worded army.order.<order>.
static func order_word(order: String) -> Dictionary:
	return Msg.make("army.order." + order)


## Whether an arm has a figure of its own to drill: some war_drills row lists
## it. The guns have none (army_art gives them the spearman as a map stand-in,
## which the folio never shows), so the folio draws their icon instead.
static func modelled(repo: DataRepository, arm: String) -> bool:
	for d: Dictionary in repo.war_drills:
		if arm in (d["arms"] as PackedStringArray):
			return true
	return false


static func drills_for(repo: DataRepository, arm: String, clips: PackedStringArray) -> Array:
	var out: Array = []
	for d: Dictionary in repo.war_drills:
		if not arm in (d["arms"] as PackedStringArray):
			continue
		for name: String in clips:
			if name.to_upper().ends_with(String(d["clip"])):
				out.append({"key": String(d["key"]), "label": DataRepository.authored(d, "label"), "clip_name": name})
				break
	return out


static func current_drill(drills: Array, order: String) -> int:
	var want := WarRoom.pose_action(order)
	for i in drills.size():
		if String(drills[i]["clip_name"]).to_upper().ends_with(want):
			return i
	return 0
