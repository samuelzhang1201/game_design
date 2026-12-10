class_name WarPieceSlip
extends RefCounted
## The slip a pointer resting on a WAR ROOM piece raises (
## 棋子的tooltip显示基本战斗数据): the unit the piece stands for (one piece a
## unit, spec 2026-10-07-army-split-and-ground §5.4; `lines` still lists several
## when given them) with its arm and heads, its defend and attack on the
## ground where it stands now (ArmySystem.power), its readiness and morale, and
## its supplies with the days they last ("Supplies 1,240 (≈ 18 days)") —
## and a supply line broken because its town lies ahead of it, its name in
## rubric (`SupplyLines.slip_words`). Pure and read-only; only the player's own regiments are pieces.


## One reading per regiment code, in the order given.
static func reading(repo: DataRepository, state: GameState, codes: Array) -> Array:
	var out: Array = []
	for c: Variant in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg.is_empty():
			continue
		var st := Units.record_or_start(repo, state, code)
		if st.is_empty():
			st = ArmySystem.starting_state(repo, reg)
		var heads := ArmySystem.living_count(repo, state, code)
		var supplies := int(st.get("supplies", 0))
		var use := ArmySystem.supply_use(repo, reg, state)
		out.append({"code": code, "label": String(reg.get("label", code)),
			"arm": MapObjects.regiment_arm(repo, reg), "naval": String(reg.get("is_naval", "0")) == "1",
			"heads": heads, "fit": ArmySystem.fit_count(repo, state, code),
			"defend": ArmySystem.power(repo, state, code, "defend"),
			"attack": ArmySystem.power(repo, state, code, "attack"),
			"readiness": ArmySystem.bars_of(repo, state, code).x,
			"morale": int(st.get("morale", 0)), "supplies": supplies,
			"days": ArmySystem.days_in_hand(supplies, use) if use > 0 else -1,
			"line_broken": SupplyLines.slip_words(repo, state, code)})
	return out


## The slip's lines (WarHoverSlip's kinds). One regiment: its name, then its
## arm and heads, its fighting figures, its readiness and morale, its stores.
## Several (a garrison): the garrison's name, then each regiment briefly.
static func lines(repo: DataRepository, readings: Array, town := "") -> Array:
	var out: Array = []
	if readings.size() == 1:
		var r: Dictionary = readings[0]
		out.append({"text": String(r["label"]), "kind": "title"})
		out.append({"text": _strength(repo, r), "kind": "sub"})
		out.append({"text": Msg.make("war.slip.fight", {"defend": Intel.num(int(r["defend"])), "attack": Intel.num(int(r["attack"]))}),
			"kind": "line"})
		out.append({"text": _readiness(r), "kind": "line"})
		out.append({"text": supplies_text(r), "kind": "line"})
		var broken: Dictionary = r.get("line_broken", {})
		if not broken.is_empty():   # its supply town ahead of it (ruling 20 kept daily)
			out.append({"text": String(broken["title"]), "kind": "rubric"})
			out.append({"text": String(broken["text"]), "kind": "line"})
		return out
	var heads := 0
	for r: Dictionary in readings:
		heads += int(r["heads"])
	var known := repo.burgs.has(town) and String((repo.burgs[town] as Dictionary).get("label", "")) != ""
	out.append({"text": Msg.make("war.slip.garrison_of", {"town": town}) if known else Msg.make("war.slip.garrison"), "kind": "title"})
	out.append({"text": Msg.make("war.slip.garrison_size", {"n": readings.size(), "men": Intel.num(heads)}), "kind": "sub"})
	for r: Dictionary in readings:
		out.append({"text": "", "kind": "rule"})
		out.append({"text": String(r["label"]), "kind": "rubric"})
		out.append({"text": Msg.make("war.slip.strength_fight", {"strength": _strength(repo, r), "defend": Intel.num(int(r["defend"])),
			"attack": Intel.num(int(r["attack"]))}), "kind": "line"})
		out.append({"text": Msg.make("words.list", {"parts": [_readiness(r), supplies_text(r)]}), "kind": "line"})
		var broken: Dictionary = r.get("line_broken", {})
		if not broken.is_empty():
			out.append({"text": Msg.make("war.slip.broken", {"title": broken["title"], "why": broken["text"]}), "kind": "line"})
	return out


## "Supplies 1,240 (≈ 18 days)" (the bracket's spaces unbreakable, in the
## words); a banner that eats nothing, the bare figure. A message.
static func supplies_text(r: Dictionary) -> Dictionary:
	var days := int(r["days"])
	if days >= 0:
		return Msg.make("war.slip.supplies_days", {"supplies": Intel.num(int(r["supplies"])), "n": days})
	return Msg.make("war.slip.supplies", {"supplies": Intel.num(int(r["supplies"]))})


## "Cavalry · 1,600 men (1,550 fit)"; a fleet counts its ships. A message.
static func _strength(repo: DataRepository, r: Dictionary) -> Dictionary:
	var arm := String(r["arm"])
	var p := {"arm_label": String((repo.resource_icons.get(arm, {}) as Dictionary).get("label", arm.capitalize())),
		"heads": Intel.num(int(r["heads"])),
		"fit": Msg.make("war.slip.fit", {"fit": Intel.num(int(r["fit"]))}) if int(r["fit"]) < int(r["heads"]) else ""}
	return Msg.make("war.slip.ships", p) if bool(r["naval"]) else Msg.make("war.slip.men", p)


## "Readiness 81% · Morale 75", a message.
static func _readiness(r: Dictionary) -> Dictionary:
	@warning_ignore("integer_division")  # whole per cent
	return Msg.make("war.slip.readiness", {"pct": int(r["readiness"]) / 10, "morale": int(r["morale"])})
