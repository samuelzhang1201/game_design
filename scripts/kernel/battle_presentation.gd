class_name BattlePresentation
extends RefCounted
## The view receives copied facts and delivered estimates, never battle truth.

static func snapshot(repo: DataRepository, state: GameState, realm: String) -> Dictionary:
	var out := {"battles": [], "decision": {}, "enemies": [], "reports": [], "detailed_reports": [], "prisoners": {}}
	if state == null or realm != repo.resolve_realm("player_realm"):
		return out
	for battle: Dictionary in state.battles:
		var units: Array = []
		var side := ""
		for candidate: String in BattleSystem.SIDES:
			for code: String in battle.get(candidate, []):
				if not state.regiments.has(code) or ArmySystem.realm_of(repo, code, state) != realm:
					continue
				side = candidate
				var reading := known_unit(repo, state, code)
				var commander := UnitRoster.commander_of(state, code)
				var unit := {"code": code, "label": String(Units.row(repo, code, state).get("label", code)),
					"known": not reading.is_empty(),
					"commander": state.characters[commander].display_name if state.characters.has(commander) else Msg.make("battle.field_officers")}
				if not reading.is_empty():
					for key: String in ["fit", "wounded", "morale", "supplies"]: unit[key] = int(reading[key])
					unit["observed_day"] = int(reading.day)
				units.append(unit)
		if units.is_empty():
			continue
		var id := int(battle["id"])
		out["battles"].append({"id": id, "place": BattleSystem.place_label(repo, state, battle),
			"units": units, "action": BattleOrders.kind(battle, side),
			"formation": String(battle.get("formations", {}).get(side, {}).get("current", "line")),
			"agreements": BattleRules.summary(repo, battle), "king_present": KingSystem.present(repo, state, id),
			"orders": order_options(repo, state, battle, side, String(units[0]["code"])),
			"warrants": warrants(state, id), "formation_view": formation_view(repo, state, battle, side),
			"duel": duel_view(repo, state, battle)})
	var keys := state.sightings.keys()
	keys.sort()
	for key: String in keys:
		var sight: Dictionary = state.sightings[key]
		out["enemies"].append({"code": String(sight.get("code", key)), "kind": String(sight.get("kind", "unit")),
			"x_m": int(sight.get("x_m", 0)), "y_m": int(sight.get("y_m", 0)),
			"estimate": int(sight.get("men", 0)), "source": String(sight.get("source", "unknown")),
			"observed_day": int(sight.get("day", 0))})
	var pending: Dictionary = state.day_resolution.get("pending_decision", {})
	if not pending.is_empty() and String(pending.get("selected", "")) == "":
		out["decision"] = decision(repo, state, pending)
	for report: Dictionary in state.king_state.get("battle_reports", []):
		# the report's title and its facts' texts, each a message or a sentence: the
		# battle panel words and joins them
		var lines: Array = [report.get("title", Msg.make("letter.title.king_report"))]
		for fact: Dictionary in report.get("facts", []):
			lines.append(fact.get("text", ""))
		out["reports"].append({"battle_id": int(report.get("battle_id", -1)),
			"day": int(report.get("day", 0)), "received_day": int(report.get("received_day", 0)),
			"lines": lines})
	out.detailed_reports = detailed_reports(state, realm)
	out["prisoners"] = prisoner_view(repo, state, realm)
	for token: String in state.battle_events:
		var record: Dictionary = state.battle_events[token]
		if int(record.get("received_day", -1)) < 0 or String(record.get("selected", "")) == "": continue
		var receipt: Dictionary = record.get("receipt", {})
		out["reports"].append({"token": token, "battle_id": int(record.get("battle_id", -1)),
			"day": int(record.get("day", 0)), "received_day": int(record["received_day"]),
			"lines": [Msg.make("battle.report_line", {"title": StorySource.title_of(repo, String(record.get("event_id", "")), Msg.make("battle.title.report")),
				"choice": BattleEvents.choice_label(repo, String(record.get("event_id", "")), String(record["selected"])), "reason": receipt.get("reason", "")})]})
	return out

## A unit's place in its battle's sequence, for the view and any text: "forming" (walking to its
## line), "standoff" (formed, out of the rounds: its stand-off days, or clear but no round has
## taken it yet) or "fight" (a round fought with it in). A fought battle whose journal holds no
## round (an older save) counts every clear unit as fighting.
static func unit_phase(repo: DataRepository, state: GameState, battle: Dictionary, code: String) -> String:
	if not Msg.is_blank(BattleDeployment.standing_off(repo, state, battle, code)):
		return "standoff" if battle.get("formed_day", {}).has(code) else "forming"
	if int(battle.get("rounds", 0)) <= 0:
		return "standoff"
	var journaled := false
	for event: Dictionary in battle.get("report_events", []):
		if event.get("kind", "") != "round": continue
		journaled = true
		if code in event.get("att", []) or code in event.get("def", []): return "fight"
	return "standoff" if journaled else "fight"

## How the battle ended is told once, in the outcome, and in words (BattleReport.end_words) whether
## or not the report was filed with them.
static func __word_ending(report: Dictionary) -> void:
	report["events"] = (report.get("events", []) as Array).filter(func(row: Dictionary) -> bool: return row.get("kind", "") != "end")
	var outcome: Dictionary = report.get("outcome", {})
	outcome.merge(BattleReport.end_words(outcome))


## Frozen battle totals and subsequent received transactions have separate histories.
static func detailed_reports(state: GameState, realm: String) -> Array:
	var reports := {}
	var batch_battles := {}
	var received: Array = state.king_state.get("battle_reports", [])
	for report: Dictionary in received:
		var detail: Dictionary = report.get("details", {})
		if not detail.is_empty() and not reports.has(int(detail.battle_id)):
			var copy := detail.duplicate(true)
			copy["received_day"] = int(report.get("received_day", 0))
			copy["settlements"] = []
			__word_ending(copy)
			reports[int(detail.battle_id)] = copy
		for batch: Dictionary in detail.get("prisoners", []):
			batch_battles[String(batch.id)] = int(detail.battle_id)
		for batch: Dictionary in report.get("custody", []):
			batch_battles[String(batch.id)] = int(batch.battle_id)
	for report: Dictionary in received:
		for settlement: Dictionary in report.get("settlements", []):
			var id := int(settlement.get("battle_id", report.get("battle_id", -1)))
			if reports.has(id) and not settlement in reports[id].settlements:
				reports[id].settlements.append(settlement.duplicate(true))
	for proposal: Dictionary in state.prisoner_proposals.values():
		var visible := PrisonerCommunications.projection(state, String(proposal.request.id))
		if visible.get("status", "") != "fulfilled" or not realm in proposal.get("frozen", {}).get("required_parties", []): continue
		var result: Dictionary = visible.get("result", {})
		var by_battle := {}
		for civilian: Dictionary in result.get("civilians", []):
			var id := int(batch_battles.get(String(civilian.batch_id), -1))
			if not reports.has(id): continue
			if not by_battle.has(id): by_battle[id] = []
			by_battle[id].append(civilian.duplicate(true))
		for id: int in by_battle:
			var settlement := result.duplicate(true)
			settlement["battle_id"] = id
			settlement["kind"] = proposal.get("request", {}).get("kind", "")
			settlement["civilians"] = by_battle[id]
			settlement["released"] = 0
			for civilian: Dictionary in by_battle[id]: settlement.released += int(civilian.count)
			var duplicate := false
			for existing: Dictionary in reports[id].settlements:
				if existing.get("id", "") == result.get("id", "") and result.has("id"): duplicate = true
			if not duplicate: reports[id].settlements.append(settlement)
	return reports.values()

## The battle's duel for the result: who rode, which side won and which is the crown's, the
## fate and its effects; {} while none stands.
static func duel_view(repo: DataRepository, state: GameState, battle: Dictionary) -> Dictionary:
	var duel: Dictionary = (battle.get("rites", {}) as Dictionary).get("duel", {})
	if duel.is_empty():
		return {}
	return {"winner": String(duel["winner"]), "crown_side": BattleParley.crown_side(state, battle),
		"called_by": String(duel["called_by"]), "refused_by": String(duel["refused_by"]),
		"lapsed": bool(duel["lapsed"]), "crown": man_view(repo, state, String(duel["crown"])),
		"enemy": man_view(repo, state, String(duel["enemy"])), "fate": String(duel["fate"]),
		"effects": (duel["effects"] as Array).duplicate(true)}

static func formation_view(repo: DataRepository, state: GameState, battle: Dictionary, side: String) -> Dictionary:
	# Suitability hints use our terrain and centre; unseen enemy positions cannot colour them.
	var own := battle.duplicate(true)
	own["def" if side == "att" else "att"] = []
	return BattleRules.encounter_view(repo, state, own)

static func decision(repo: DataRepository, state: GameState, pending: Dictionary) -> Dictionary:
	var out := {"token": String(pending.get("token", "")), "kind": String(pending.get("kind", "")),
		"battle_id": int(pending.get("battle_id", -1)), "selected": String(pending.get("selected", ""))}
	if out["kind"] == "encounter":
		out["choices"] = ["continue"]
	elif out["kind"] == "battle_event":
		var record: Dictionary = state.battle_events.get(out["token"], {})
		var id := String(record.get("event_id", ""))
		out["event_id"] = id
		out["title"] = StorySource.title_of(repo, id, Msg.make("battle.title.decision"))   # a data title, or a message
		out["scene"] = StorySource.scene_of(repo, id)
		out["art_key"] = String(repo.battle_events.get(id, {}).get("art_key", ""))
		out["options"] = BattleEvents.choices_for(repo, state, record)
	elif out["kind"] == BattleParley.KIND:
		__parley_view(repo, state, pending, out)
	elif out["kind"] == BattleTacticChoice.KIND:
		__tactics_view(repo, state, out)
	return out


## The choice of tactics for the king: each of his units that has one, with what its commander
## would do (`pick`) and every tactic of its arm: why it cannot be taken, what it is worth, and
## which tactics it beats and loses to. `place_pack`: half way from the field to his line, where a
## camera sees both and his nearer. `hint`: his commander's word on one unit of the foe, {} for
## none. What the foe has truly chosen is told nowhere here.
static func __tactics_view(repo: DataRepository, state: GameState, out: Dictionary) -> void:
	var battle := BattleSystem.battle_by_id(state, int(out["battle_id"]))
	var mine := BattleTacticChoice.crown_units(repo, state, battle)
	var line := Vector2.ZERO
	for code: String in mine:
		line += Vector2(Units.at_m(repo, state, code)) / mine.size()
	out["place_pack"] = ArmyRoute.metres_to_pack(repo, Vector2i((line + Vector2(int(battle["place_x_m"]), int(battle["place_y_m"]))) / 2.0))
	out["units"] = []
	for code: String in mine:
		var options := BattleTacticChoice.options(repo, state, battle, code)
		for option: Dictionary in options:
			var row: Dictionary = repo.battle_tactics[option["tactic"]]
			for key: String in ["stance", "attack_permille", "defence_permille", "flanked_permille"]:
				option[key] = row[key]
			option.merge(BattleTactics.edges(repo, option["tactic"]))
		var cell := BattleLines.cell_of(battle, code)
		out["units"].append({"code": code, "label": String(Units.row(repo, code, state).get("label", code)),
			"arm": BattleTacticUse.arm_of(repo, state, code), "line": int(cell.get("line", -1)), "file": int(cell.get("file", 0)),
			"pick": BattleTacticChoice.pick(repo, state, battle, code), "options": options})
	out["hint"] = hint_view(repo, state, battle.get("hint", {}))


## The word of the crown's commander on the foe's tactic, for the panel and the report: his name,
## the arm he speaks of, the tactic he names and how sure he sounds (0 to 2).
static func hint_view(repo: DataRepository, state: GameState, hint: Dictionary) -> Dictionary:
	if hint.is_empty():
		return {}
	var man := man_view(repo, state, String(hint["by"]))
	return {"name": man.get("name", ""), "portrait_id": man.get("portrait_id", ""), "tactic": String(hint["tactic"]),
		"arm": String(repo.battle_tactics[hint["tactic"]]["arm"]), "sure": int(hint["sure"])}


## The parley's choice for the king: where the lines stand, the enemy's champion when he
## called, each of the crown's men with his odds in words, his worst fate and his price, and
## what a refusal costs. Every price is the charge's own rule (BattleParley.champion_price,
## refusal_price).
static func __parley_view(repo: DataRepository, state: GameState, pending: Dictionary, out: Dictionary) -> void:
	var battle := BattleSystem.battle_by_id(state, int(out["battle_id"]))
	if String(pending.get("step", "")) == BattleEnvoys.STEP:
		out.merge(BattleEnvoysView.asked(repo, state, battle, pending))
		return
	var crown := BattleParley.crown_side(state, battle)
	var called := String(pending.get("called", ""))
	var foe := BattleParley.best_fighter(state, BattleParley.champions(repo, state, battle, "def" if crown == "att" else "att")) if called == "" else called
	var margin := int(repo.bal("duel_odds_word_margin_permille"))
	out["step"] = String(pending.get("step", "duel"))
	out["place"] = BattleSystem.place_label(repo, state, battle)
	out["place_pack"] = ArmyRoute.metres_to_pack(repo, Vector2i(int(battle.get("place_x_m", 0)), int(battle.get("place_y_m", 0))))
	out["enemy"] = man_view(repo, state, called) if called != "" else {}
	var options: Array = []
	for choice: String in pending.get("choices", []):
		if not choice.begins_with("champion:"):
			options.append({"choice": choice, "price": BattleParley.refusal_price(repo, state, battle, called) if choice == "refuse" else []})
			continue
		var id := choice.trim_prefix("champion:")
		var word := "even"
		var even := int(repo.bal("duel_odds_base_permille"))
		if foe != "":
			var odds := BattleParley.odds_permille(repo, state.characters[id], state.characters[foe])
			word = "better" if odds > even + margin else ("worse" if odds < even - margin else "even")
		var story := BattleParley.is_story_cast(repo, id)
		options.append({"choice": choice, "man": man_view(repo, state, id), "odds_word": Msg.make("battle.duel.odds." + word),
			"worst": Msg.make("battle.duel.worst." + ("wounded" if story else "killed")),
			"price": BattleParley.champion_price(repo, state, battle, called, id)})
	out["options"] = options


## A man for the view: name, house, portrait key and the two stats a duel turns on.
static func man_view(repo: DataRepository, state: GameState, id: String) -> Dictionary:
	var c: Character = state.characters.get(id) as Character
	if c == null:
		return {}
	return {"id": id, "name": c.display_name, "house": c.family_name,
		"portrait_id": String((repo.commanders.get(id, {}) as Dictionary).get("portrait_key", id)),
		"martial": int(c.skills.get("sk_martial", 50)), "boldness": int(c.attributes.get("boldness", 50))}

static func warrants(state: GameState, id: int) -> Array:
	var out: Array = []
	for token: String in state.battle_orders:
		var row: Dictionary = state.battle_orders[token]
		if BattleSystem.canonical(state, int(row.get("request", {}).get("battle_id", -1))) != BattleSystem.canonical(state, id):
			continue
		out.append({"id": token, "kind": String(row["request"].get("kind", "")),
			"status": String(row.get("status", "")), "reserved_gold": int(row.get("reserved_gold", 0)),
			"reason": row.get("reason", "")})
	return out

static func order_options(repo: DataRepository, state: GameState, battle: Dictionary, side: String, code: String) -> Array:
	var out: Array = []
	var actions := ActionSystem.new(repo)
	for kind: String in repo.battle_orders:
		if battle.has("tactics") and kind in ["attack", "hold"] and BattleOrders.kind(battle, side) != "retreat":
			continue   # each unit's tactic says which; the side's order only turns back a retreat
		var row: Dictionary = repo.battle_orders[kind]
		var params := {"regiment": code, "battle_id": int(battle["id"]), "kind": kind,
			"request_id": "preview:%d:%s" % [int(battle["id"]), kind]}
		var req := ActionRequest.make("BATTLE_ORDER", params)
		var quote := BattleOrders.preview(repo, state, ActionValidators.battle_warrant(repo, req, state))
		var fee := ActionValidators.fee_for(repo, state, code)
		var reserve := int(quote["reserved_gold"])
		var filing := int(OrderCosts.gold_of(repo, "BATTLE_ORDER")) if fee == 0 and reserve == 0 and kind != "surrender" else 0
		var cooldown := maxi(0, int(battle.get("inspire_cooldown", {}).get(side, 0)) - state.absolute_day()) if kind == "inspire" else 0
		out.append({"id": kind, "label": DataRepository.authored(row, "label"), "regiment": code,
			"reason": actions.validate(req, state), "courier_gold": fee, "filing_gold": filing,
			"reserved_gold": reserve, "cooldown_days": cooldown,
			"effects_text": effect_text(kind, row), "local": KingSystem.can_command(repo, state, code)})
	return out

## One crown unit's task choices and ledger status on its battlefield; empty off any.
## Opponents are named only (seen in contact); their strength stays with intel.
static func task_view(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	if state == null or not state.regiments.has(code) or ArmySystem.is_foe(state, code) \
			or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm"):
		return {}
	for battle: Dictionary in state.battles:
		var side := BattleRules.side_of(battle, code)
		if side == "":
			continue
		var out := {"battle_id": int(battle["id"]), "place": BattleSystem.place_label(repo, state, battle),
			"tasks": [], "targets": [], "current": {}, "pending": [], "refused": {}}
		for task: String in repo.battle_behaviors:
			out.tasks.append({"id": task, "label": _task_label(repo, task)})
		for enemy: String in battle["def" if side == "att" else "att"]:
			# Remote battlefield membership names a target; only royal observation can filter its live condition.
			if not local_unit(repo, state, enemy) or (Units.can_fight(repo, state, enemy) \
					and not bool(Units.record(state, enemy).get("captured", false))):
				out.targets.append({"code": enemy, "label": String(Units.row(repo, enemy, state).get("label", enemy))})
		var ledger: Dictionary = state.unit_tasks.get(code, {})
		var newest := -1
		for id: String in ledger.get("orders", {}):
			var record: Dictionary = ledger["orders"][id]
			if BattleSystem.canonical(state, int(record["request"]["battle_id"])) != int(battle["id"]):
				continue
			var row := _task_row(repo, state, record)
			if id == String(ledger.get("current_id", "")):
				out.current = row
			elif record["status"] == "pending":
				out.pending.append(row)
			elif record["status"] in ["invalid", "superseded"] and int(record["sequence"]) > newest:
				newest = int(record["sequence"])
				out.refused = row
		out.pending.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a.sequence < b.sequence)
		return out
	return {}

## A unit task's name as its mirrored cell (a message); the code of one the table lacks.
static func _task_label(repo: DataRepository, task: String) -> Variant:
	return DataRepository.label_of_code(repo.battle_behaviors, task)

static func _task_row(repo: DataRepository, state: GameState, record: Dictionary) -> Dictionary:
	var request: Dictionary = record["request"]
	var task := String(request["task"])
	var target := String(request["target_unit"])
	var formation: Dictionary = repo.battle_formations.get(String(request["formation"]), {})
	return {"id": String(request["id"]), "sequence": int(record["sequence"]), "status": String(record["status"]),
		"reason": record.get("reason", ""),
		"task": Msg.make("battle.task.cancel") if task == "cancel" else _task_label(repo, task),
		"target": "" if target == "" else String(Units.row(repo, target, state).get("label", target)),
		"formation": DataRepository.authored(formation, "label")}

## The exact request and its validation using observable target condition:
## the refusal, the filing gold, the courier fee (none when local or joining a
## waiting courier) and whether it is delivered here. Task "cancel" cancels.
static func task_quote(repo: DataRepository, state: GameState, code: String, task: String,
		target := "", formation := "") -> Dictionary:
	var view := task_view(repo, state, code)
	if view.is_empty():
		return {"reason": Msg.make("order.refused.unit_task_not_on_battlefield"), "params": {}, "action_code": ""}
	var id := int(view["battle_id"])
	var params := {"request_id": "task-ui:%d:%s:%d" % [id, code, int(state.unit_tasks.get(code, {}).get("issued_sequence", 0)) + 1],
		"regiment": code, "battle_id": id}
	var action := "BATTLE_TASK_CANCEL" if task == "cancel" else "BATTLE_TASK"
	if action == "BATTLE_TASK":
		params.merge({"task": task, "target_unit": target, "formation": formation})
	var actions := ActionSystem.new(repo)
	return {"action_code": action, "params": params,
		"reason": actions.validate(ActionRequest.make(action, params), state, local_unit(repo, state, target)),
		"filing_gold": int(OrderCosts.gold_of(repo, action)), "courier_gold": ActionValidators.fee_for(repo, state, code),
		"local": KingSystem.can_command(repo, state, code)}

## What a side action does, a message ("" for a kind with no words): each figure is a per cent of
## change from the plain 1000 permille.
static func effect_text(kind: String, row: Dictionary) -> Variant:
	match kind:
		"attack": return Msg.make("battle.effect.attack", {"attack_signed": __change_percent(row["attack_permille"]), "defence_signed": __change_percent(row["defence_permille"]),
			"supply": int(row["extra_supply_permille"]) / 10})
		"hold": return Msg.make("battle.effect.hold", {"defence_signed": __change_percent(row["defence_permille"]), "morale": -__change_percent(row["morale_decay_permille"])})
		"inspire": return Msg.make("battle.effect.inspire", {"morale": int(row["morale_gain"]), "king": int(row["king_morale_bonus"]), "slower": -__change_percent(row["inspire_morale_decay_permille"]), "resist_days": int(row["inspire_duration_days"]), "cooldown_days": int(row["cooldown_days"])})
		"retreat": return Msg.make("battle.effect.retreat")
		"surrender": return Msg.make("battle.effect.surrender")
	return ""


@warning_ignore("integer_division")
static func __change_percent(permille: int) -> int:
	return (permille - 1000) / 10


## What the 3D map draws of the battles the crown knows. `fields` has one row for each battle with a
## unit of the crown's in it: its id, its place in words and on the pack, and the units in it the
## crown sees.
static func map_snapshot(repo: DataRepository, state: GameState, realm: String) -> Dictionary:
	var out := {"map_units": {}, "battle_signals": [], "duel_shows": [], "envoy_shows": [], "fields": []}
	if state == null or state.battles.is_empty() or realm != repo.resolve_realm("player_realm"): return out
	var seen := Sighting.seen_foes(repo, state)
	for battle: Dictionary in state.battles:
		var meeting := BattleEnvoysView.meeting(repo, state, battle)
		if not meeting.is_empty():
			out["envoy_shows"].append(meeting)
		# A foe the crown sees in a fought battle fights: one clip for all, so it never tells its order.
		if int(battle.get("rounds", 0)) > 0:
			for side: String in BattleSystem.SIDES:
				for code: String in battle.get(side, []):
					if state.foes.has(code) and (Intel.dev_all or code in seen):
						out["map_units"][code] = {"action": "ATTACK"}
		for side: String in BattleSystem.SIDES:
			var own: Array[String] = []
			for code: String in battle.get(side, []):
				if state.regiments.has(code) and ArmySystem.realm_of(repo, code, state) == realm:
					own.append(code)
			if own.is_empty(): continue
			out["fields"].append({"id": int(battle["id"]), "place": BattleSystem.place_label(repo, state, battle),
				"at_pack": ArmyRoute.metres_to_pack(repo, Vector2i(int(battle.get("place_x_m", 0)), int(battle.get("place_y_m", 0)))),
				"units": (battle["att"] + battle["def"]).filter(func(code: String) -> bool:
					return not ArmySystem.is_foe(state, code) or Intel.dev_all or code in seen)})
			var action := BattleOrders.kind(battle, side)
			for code: String in own:
				var clip := "GARRISON"
				if int(battle.get("rounds", 0)) > 0:
					clip = "ATTACK" if action == "attack" else "DEFEND"
				out["map_units"][code] = {"action": clip}
			var id := int(battle["id"])
			var duel: Dictionary = (battle.get("rites", {}) as Dictionary).get("duel", {})
			if int(battle.get("rounds", 0)) == 0 and int((battle.get("rites", {}) as Dictionary).get("day", -1)) == state.absolute_day() \
					and String(duel.get("winner", "")) != "" and not out["duel_shows"].any(func(show: Dictionary) -> bool: return show["key"] == "duel:%d" % id):
				out["duel_shows"].append({"key": "duel:%d" % id, "crown_code": String(duel["crown_code"]), "enemy_code": String(duel["enemy_code"]),
					"crown_side": BattleParley.crown_side(state, battle), "winner": String(duel["winner"]), "fate": String(duel["fate"]),
					"passes": int(duel["passes"])})
			if "red_flag" in BattleRules.legal_actions(repo, state, id, side):
				out["battle_signals"].append({"key": "%d:%s:refusal" % [id, side], "kind": "refusal", "unit_code": own[0]})
			if int(battle.get("rounds", 0)) == 0:
				var herald := ""
				var other := "def" if side == "att" else "att"
				for code: String in own:
					for target: String in battle.get(other, []):
						if BattleRules.binds(battle, "herald_safety", "protect", state.absolute_day(), [code], target):
							herald = code
							break
					if herald != "": break
				if herald != "":
					out["battle_signals"].append({"key": "%d:%s:herald" % [id, side], "kind": "herald", "unit_code": herald})
	return out

## Whether the king sees unit `code` with his own eyes: he is by it, or it is his and he is at the
## battle it fights in.
static func local_unit(repo: DataRepository, state: GameState, code: String) -> bool:
	var unit := Units.record_or_start(repo, state, code)
	return not unit.is_empty() and (Units.within(KingSystem.position(state),
		Vector2i(int(unit.get("x_m", 0)), int(unit.get("y_m", 0))), int(repo.bal("king_command_radius_m")))
		or KingSystem.attends_battle_of(repo, state, code))

## Copied observations travel with a report. Reading an own holder is not delivery.
static func custody_observations(repo: DataRepository, state: GameState, realm: String, battle_id := -1) -> Array:
	var out: Array = []
	var batches: Array = state.prisoner_batches.values()
	var observed_day := state.absolute_day()
	if battle_id >= 0:
		var record: Dictionary = state.battle_records.get(str(battle_id), {})
		batches = record.custody if record.has("custody") else BattleReport.custody_batches(repo, state, battle_id)
		if record.has("custody"): observed_day = int(record.end_day)
	batches = batches.duplicate()
	batches.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a.id) < String(b.id))
	for batch: Dictionary in batches:
		var id := String(batch.id)
		var holder := String(batch.get("holder_code", ""))
		var holder_realm := ArmySystem.realm_of(repo, holder, state) if holder != "" else ""
		if holder_realm != realm and batch.get("origin_realm", "") != realm and not realm in batch.get("previous_holder_realms", []) and not local_unit(repo, state, holder): continue
		var named: Array = []
		for person: String in batch.get("named_ids", []):
			var character: Character = state.characters.get(person) as Character
			if person == "you" or (character != null and character.category == "player"): continue
			named.append({"id": person, "name": character.display_name if character != null else person})
		out.append({"id": id, "holder_code": holder, "holder_label": String(Units.row(repo, holder, state).get("label", holder)) if holder != "" else Msg.make("battle.prisoner.released"),
			"holder_realm": holder_realm, "holder_realm_label": repo.realm_label(holder_realm) if holder_realm != "" else "",
			"captor_code": PrisonerSystem.captor_of(batch), "origin_realm": batch.get("origin_realm", ""),
			"origin_label": repo.realm_label(String(batch.get("origin_realm", ""))),
			"count": int(batch.commoners) + int(batch.nobles) if batch.get("disposition", "") == "held" else 0,
			"commoners": int(batch.commoners), "nobles": int(batch.nobles), "wounded_count": int(batch.wounded_subset),
			"named": named, "battle_id": int(batch.get("battle_id", -1)), "historical_count": int(batch.get("initial_count", int(batch.commoners) + int(batch.nobles))),
			"released_count": int(batch.get("released_count", 0)), "observed_day": observed_day, "current_verified": false, "reason": batch.get("reason", "")})
	return out

static func prisoner_view(repo: DataRepository, state: GameState, realm: String) -> Dictionary:
	var known := {}
	for report: Dictionary in state.king_state.get("battle_reports", []):
		for row: Dictionary in report.get("custody", []):
			if not known.has(row.id) or int(row.observed_day) > int(known[row.id].observed_day): known[row.id] = row.duplicate(true)
	# Only a local fulfillment or a received receipt updates remote custody.
	for proposal: Dictionary in state.prisoner_proposals.values():
		var visible := PrisonerCommunications.projection(state, String(proposal.request.id))
		if visible.get("status", "") != "fulfilled" or not realm in proposal.get("frozen", {}).get("required_parties", []): continue
		for civilian: Dictionary in visible.get("result", {}).get("civilians", []):
			var id := String(civilian.batch_id)
			if not known.has(id): continue
			var newly_released := maxi(0, int(civilian.get("released_total", 0)) - int(known[id].get("released_count", 0)))
			if newly_released == 0: continue
			known[id].count = int(civilian.get("remaining_count", maxi(0, int(known[id].count) - newly_released)))
			known[id].released_count = int(civilian.released_total)
			known[id].wounded_count = int(civilian.get("remaining_wounded", maxi(0, int(known[id].wounded_count) - int(civilian.wounded_count))))
			for person: String in civilian.get("named_ids", []):
				known[id].named = known[id].named.filter(func(row: Dictionary) -> bool: return row.id != person)
	for row: Dictionary in custody_observations(repo, state, realm):
		var observing := String(row.holder_code) if String(row.holder_code) != "" else String(row.captor_code)
		if not local_unit(repo, state, observing): continue
		row.current_verified = true
		known[row.id] = row
	# A holder gone from the roster, a militia sent home, is never near the king again: its town tells who has them now.
	for row: Dictionary in known.values():
		if row.holder_code == "" or not Units.row(repo, String(row.holder_code), state).is_empty(): continue
		var batch: Dictionary = state.prisoner_batches[row.id]
		row.holder_code = String(batch.holder_code)
		row.holder_label = Units.row(repo, row.holder_code, state).get("label", Msg.make("battle.prisoner.released"))
		row.count = int(batch.commoners) + int(batch.nobles) if batch.disposition == "held" else 0
	var batches: Array = []
	var current := 0
	var historical := 0
	var ids := known.keys()
	ids.sort()
	for id: String in ids:
		var row: Dictionary = known[id]
		current += int(row.count)
		historical += int(row.historical_count)
		if int(row.count) > 0: batches.append(row)
	var proposals: Array = []
	for id: String in state.prisoner_proposals:
		var row: Dictionary = state.prisoner_proposals[id]
		if not realm in row.get("frozen", {}).get("required_parties", []): continue
		var visible := PrisonerCommunications.projection(state, id)
		for payment: Dictionary in visible.result.get("payments", []):
			payment["holder_label"] = Units.row(repo, String(payment.get("holder_code", "")), state).get("label", Msg.make("battle.prisoner.holding"))
		proposals.append({"id": id, "kind": row.request.kind, "status": visible.status, "reason": visible.reason, "request": row.request.duplicate(true),
			"required_parties": row.frozen.required_parties.duplicate(), "consents": visible.consents,
			"result": visible.result, "valuation": row.get("proposal_result", {}).get("valuation", {}).duplicate(true)})
	var next := state.prisoner_proposals.size() + 1
	while state.prisoner_proposals.has("prisoner-ui:%d" % next): next += 1
	var realm_labels := {}
	for code: String in repo.kingdoms: realm_labels[code] = repo.realm_label(code)
	return {"batches": batches, "proposals": proposals, "current_count": current, "historical_captured": historical, "realm_labels": realm_labels,
		"player_realm": realm, "next_proposal_id": "prisoner-ui:%d" % next}

## Shared by the map's regiment card and the military panel: remote live losses are private.
static func awaits_report(repo: DataRepository, state: GameState, code: String) -> bool:
	if state == null or local_unit(repo, state, code): return false
	for battle: Dictionary in state.battles:
		for side: String in BattleSystem.SIDES:
			if code in battle.get(side, []): return true
	for record: Dictionary in state.battle_records.values():
		var involved := false
		for row: Dictionary in record.get("participants", []):
			if row.code == code: involved = true
		if not involved: continue
		var received := false
		for report: Dictionary in state.king_state.get("battle_reports", []):
			if int(report.get("details", {}).get("battle_id", -1)) == int(record.battle_id): received = true
		if not received: return true
	return false

static func known_unit(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var entry := Units.record_or_start(repo, state, code)
	if not awaits_report(repo, state, code):
		return {"fit": MilitaryRoster.fit(state, code), "wounded": MilitaryRoster.living(state, code) - MilitaryRoster.fit(state, code),
			"morale": int(entry.get("morale", 0)), "supplies": int(entry.get("supplies", 0)), "day": state.absolute_day()}
	var known := {}
	for report: Dictionary in state.king_state.get("battle_reports", []):
		var reading: Dictionary = report.get("unit_readings", {}).get(code, {})
		if not reading.is_empty() and int(reading.day) > int(known.get("day", -1)): known = reading.duplicate(true)
	return known
