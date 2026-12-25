class_name BattlePresentation
extends RefCounted
## The view receives copied facts and delivered estimates, never battle truth.

## One battle's result as the crown has it: what it was told, the day it heard, and what was settled
## since.
class Result:
	extends RefCounted
	var told: KingReport.Told
	var received_day := 0
	var settlements: Array[KingReport.Settlement] = []

static func snapshot(repo: DataRepository, state: GameState, realm: String) -> BattleView:
	var out := BattleView.new()
	if state == null or realm != repo.resolve_realm("player_realm"):
		return out
	for battle: Battle in state.battles:
		var field := __field(repo, state, battle, realm)
		if field != null:
			out.battles.append(field)
	var keys := state.sightings.keys()
	keys.sort()
	for key: String in keys:
		out.enemies.append(state.sightings[key].clone() as Sighting)
	var pending := state.day_resolution.pending_decision if state.day_resolution != null else {}
	if not pending.is_empty() and String(pending.get("selected", "")) == "":
		out.decision = decision(repo, state, pending)
	for report in state.king_state.battle_reports:
		# the report's title and its facts' texts, each a message or a sentence
		var line := BattleView.Line.new()
		line.battle_id = report.battle_id
		line.day = report.day
		line.received_day = report.received_day
		line.lines.append(report.title if report.holds("title") else Msg.make("letter.title.king_report"))
		for fact in report.facts:
			line.lines.append(fact.told())
		out.reports.append(line)
	out.detailed_reports = detailed_reports(state, realm)
	out.prisoners = prisoner_view(repo, state, realm)
	for token: String in state.battle_events:
		var record := state.battle_events[token]
		if record.received_day < 0 or record.selected == "": continue
		var line := BattleView.Line.new()
		line.token = token
		line.battle_id = record.battle_id
		line.day = record.day
		line.received_day = record.received_day
		line.lines.append(Msg.make("battle.report_line", {"title": StorySource.title_of(repo, record.event_id, Msg.make("battle.title.report")),
			"choice": BattleEvents.choice_label(repo, record.event_id, record.selected),
			"reason": record.receipt.reason if record.receipt != null else ""}))
		out.reports.append(line)
	return out

## `battle` as `realm` is told it: null when it has no unit there.
static func __field(repo: DataRepository, state: GameState, battle: Battle, realm: String) -> BattleView.Field:
	var field := BattleView.Field.new()
	var side := ""
	for candidate: String in BattleSystem.SIDES:
		for code: String in battle.side(candidate).units:
			if not state.regiments.has(code) or ArmySystem.realm_of(repo, code, state) != realm:
				continue
			side = candidate
			var unit := BattleView.Troops.new()
			var commander := UnitRoster.commander_of(state, code)
			unit.code = code
			unit.label = Units.label_of(repo, code, state, code)
			unit.commander = Msg.person(commander) if state.characters.has(commander) else Msg.make("battle.field_officers")
			unit.reading = known_unit(repo, state, code)
			field.units.append(unit)
	if field.units.is_empty():
		return null
	field.id = battle.id
	field.place = BattleSystem.place_label(repo, state, battle.town, battle.at())
	field.action = BattleOrders.kind(battle, side)
	field.agreements = BattleRules.summary(repo, battle)
	field.orders = order_options(repo, state, battle, side, field.units[0].code)
	field.warrants = warrants(state, battle.id)
	field.duel = duel_view(repo, state, battle)
	return field

## A unit's place in its battle's sequence, for the view and any text: "forming" (walking to its
## line), "standoff" (formed, out of the rounds: its stand-off days, or clear but no round has
## taken it yet) or "fight" (a round fought with it in). A fought battle whose journal holds no
## round (an older save) counts every clear unit as fighting.
static func unit_phase(repo: DataRepository, state: GameState, battle: Battle, code: String) -> String:
	if battle == null:
		return "forming"
	if not Msg.is_blank(BattleDeployment.standing_off(repo, state, battle, code)):
		return "standoff" if battle.ground.formed_day.has(code) else "forming"
	if battle.rounds <= 0:
		return "standoff"
	var journaled := false
	for event: Dictionary in battle.book.report_events:
		if event.get("kind", "") != "round": continue
		journaled = true
		if code in event.get("att", []) or code in event.get("def", []): return "fight"
	return "standoff" if journaled else "fight"

## Frozen battle totals and subsequent received transactions have separate histories. A report an
## older save filed without the ending's words is given them here.
static func detailed_reports(state: GameState, realm: String) -> Array[Result]:
	var reports: Dictionary[int, Result] = {}
	var batch_battles := {}
	var received := state.king_state.battle_reports
	for report in received:
		var detail := report.details
		if detail != null:
			if not reports.has(detail.battle_id):
				var result := Result.new()
				result.told = detail.clone() as KingReport.Told
				result.received_day = report.received_day
				var words: Variant = BattleReport.end_words(result.told.outcome.why)
				if words != null:
					result.told.outcome.reason = words
				reports[detail.battle_id] = result
			for captive in detail.prisoners:
				batch_battles[captive.id] = detail.battle_id
		for reading in report.custody:
			batch_battles[reading.id] = reading.battle_id
	for report in received:
		for settlement in report.settlements:
			var result: Result = reports.get(settlement.battle_id)
			if result != null and not result.settlements.any(func(had: KingReport.Settlement) -> bool: return had.same_as(settlement)):
				result.settlements.append(settlement.clone() as KingReport.Settlement)
	for proposal: PrisonerProposal in __known_settlements(state, realm):
		var freed := {}   # battle id -> how many of its captives went home
		for some in proposal.result.civilians:
			var id := int(batch_battles.get(some.batch_id, -1))
			if reports.has(id):
				freed[id] = int(freed.get(id, 0)) + some.count
		for id: int in freed:
			var settlement := KingReport.Settlement.new()
			settlement.battle_id = id
			settlement.kind = proposal.request.kind
			settlement.released = freed[id]
			settlement.keep("released")
			settlement.reason = proposal.result.reason
			for payment in proposal.result.payments:
				settlement.payments.append(payment.clone() as PrisonerProposal.Payment)
			reports[id].settlements.append(settlement)
	var out: Array[Result] = []
	out.assign(reports.values())
	return out

## The proposals of `realm` that were carried out, and it knows it.
static func __known_settlements(state: GameState, realm: String) -> Array[PrisonerProposal]:
	var out: Array[PrisonerProposal] = []
	for id: String in state.prisoner_proposals:
		var proposal: PrisonerProposal = state.prisoner_proposals[id]
		if realm in proposal.frozen.required_parties and PrisonerCommunications.projection(state, id).result != null:
			out.append(proposal)
	return out


## The battle's duel for the result; null while none stands.
static func duel_view(repo: DataRepository, state: GameState, battle: Battle) -> BattleView.Duel:
	var duel: Dictionary = (battle.talk.rites as Dictionary).get("duel", {})
	if duel.is_empty():
		return null
	var view := BattleView.Duel.new()
	view.winner = String(duel["winner"])
	view.crown_side = BattleParley.crown_side(state, battle)
	view.called_by = String(duel["called_by"])
	view.refused_by = String(duel["refused_by"])
	view.lapsed = bool(duel["lapsed"])
	view.crown = man_view(repo, state, String(duel["crown"]))
	view.enemy = man_view(repo, state, String(duel["enemy"]))
	view.fate = String(duel["fate"])
	for row: Dictionary in duel["effects"]:
		view.effects.append(BattleView.Moved.of(row))
	return view

## The question `pending` (the day's waiting decision) as its window is told it.
static func decision(repo: DataRepository, state: GameState, pending: Dictionary) -> DecisionView:
	var kind := String(pending.get("kind", ""))
	var battle_id := int(pending.get("battle_id", -1))
	var out: DecisionView
	if kind == "battle_event":
		out = __event_view(repo, state, String(pending.get("token", "")))
	elif kind == BattleParley.KIND:
		out = __parley_view(repo, state, pending)
	elif kind == BattleTacticChoice.KIND:
		out = __tactics_view(repo, state, battle_id)
	else:
		out = DecisionView.Encounter.new()
	out.token = String(pending.get("token", ""))
	out.kind = kind
	out.battle_id = battle_id
	out.selected = String(pending.get("selected", ""))
	return out


static func __event_view(repo: DataRepository, state: GameState, token: String) -> DecisionView.Event:
	var out := DecisionView.Event.new()
	var record: BattleEvent = state.battle_events.get(token)
	var id := record.event_id if record != null else ""
	out.event_id = id
	out.title = StorySource.title_of(repo, id, Msg.make("battle.title.decision"))   # a data title, or a message
	out.scene = StorySource.scene_of(repo, id)
	out.art_key = String(repo.battle_events.get(id, {}).get("art_key", ""))
	if record != null:
		out.options = BattleEvents.choices_for(repo, state, record)
	return out


## The choice of tactics for the king: each of his units that has one, with what its commander
## would do and every tactic of its arm.
static func __tactics_view(repo: DataRepository, state: GameState, battle_id: int) -> DecisionView.Tactics:
	var out := DecisionView.Tactics.new()
	var battle := BattleSystem.battle_by_id(state, battle_id)
	var mine := BattleTacticChoice.crown_units(repo, state, battle)
	var line := Vector2.ZERO
	for code: String in mine:
		line += Vector2(Units.at_m(repo, state, code)) / mine.size()
	out.place_pack = ArmyRoute.metres_to_pack(repo, Vector2i((line + Vector2(battle.at().x, battle.at().y)) / 2.0))
	for code: String in mine:
		var unit := DecisionView.TacticUnit.new()
		unit.options = BattleTacticChoice.options(repo, state, battle, code)
		for option in unit.options:
			var row: Dictionary = repo.battle_tactics[option.tactic]
			option.stance = String(row["stance"])
			option.attack_permille = int(row["attack_permille"])
			option.defence_permille = int(row["defence_permille"])
			option.flanked_permille = int(row["flanked_permille"])
			var edges := BattleTactics.edges(repo, option.tactic)
			option.strong.assign(edges["strong"])
			option.weak.assign(edges["weak"])
		var cell := BattleLines.cell_of(battle, code)
		unit.code = code
		unit.label = Units.label_of(repo, code, state, code)
		unit.arm = BattleTacticUse.arm_of(repo, state, code)
		unit.line = int(cell.get("line", -1))
		unit.file = int(cell.get("file", 0))
		unit.pick = BattleTacticChoice.pick(repo, state, battle, code)
		out.units.append(unit)
	out.hint = hint_view(repo, state, battle.conduct.hint)
	return out


## The word of the crown's commander on the foe's tactic, for the panel and the report; null for none.
static func hint_view(repo: DataRepository, state: GameState, hint: Dictionary) -> BattleView.Hint:
	if hint.is_empty():
		return null
	var out := BattleView.Hint.new()
	var man := man_view(repo, state, String(hint["by"]))
	if man != null:
		out.name = man.name
		out.portrait_id = man.portrait_id
	out.tactic = String(hint["tactic"])
	out.arm = String(repo.battle_tactics[hint["tactic"]]["arm"])
	out.sure = int(hint["sure"])
	return out


## The parley's choice for the king: where the lines stand, the enemy's champion when he
## called, each of the crown's men with his odds in words, his worst fate and his price, and
## what a refusal costs. Every price is the charge's own rule (BattleParley.champion_price,
## refusal_price).
static func __parley_view(repo: DataRepository, state: GameState, pending: Dictionary) -> DecisionView.Called:
	var battle := BattleSystem.battle_by_id(state, int(pending.get("battle_id", -1)))
	if String(pending.get("step", "")) == BattleEnvoys.STEP:
		return BattleEnvoysView.asked(repo, state, battle, pending)
	var out := DecisionView.Parley.new()
	var crown := BattleParley.crown_side(state, battle)
	var called := String(pending.get("called", ""))
	var foe := BattleParley.best_fighter(state, BattleParley.champions(repo, state, battle, "def" if crown == "att" else "att")) if called == "" else called
	var margin := int(repo.bal("duel_odds_word_margin_permille"))
	out.step = String(pending.get("step", "duel"))
	out.place = BattleSystem.place_label(repo, state, battle.town, battle.at())
	out.place_pack = ArmyRoute.metres_to_pack(repo, battle.at())
	out.enemy = man_view(repo, state, called) if called != "" else null
	for choice: String in pending.get("choices", []):
		var option := DecisionView.Champion.new()
		option.choice = choice
		out.options.append(option)
		if not choice.begins_with("champion:"):
			if choice == "refuse":
				option.price = BattleParley.refusal_price(repo, state, battle, called)
			continue
		var id := choice.trim_prefix("champion:")
		var word := "even"
		var even := int(repo.bal("duel_odds_base_permille"))
		if foe != "":
			var odds := BattleParley.odds_permille(repo, state.characters[id], state.characters[foe])
			word = "better" if odds > even + margin else ("worse" if odds < even - margin else "even")
		var story := BattleParley.is_story_cast(repo, id)
		option.man = man_view(repo, state, id)
		option.odds_word = Msg.make("battle.duel.odds." + word)
		option.worst = Msg.make("battle.duel.worst." + ("wounded" if story else "killed"))
		option.price = BattleParley.champion_price(repo, state, battle, called, id)
	return out


## A man for the view: name, house, portrait key and the two stats a duel turns on; null for none.
static func man_view(repo: DataRepository, state: GameState, id: String) -> BattleView.Man:
	var c: Character = state.characters.get(id) as Character
	if c == null:
		return null
	var man := BattleView.Man.new()
	man.id = id
	man.name = Msg.person(id)
	man.house = c.family_name
	man.portrait_id = repo.commissions[id].portrait_key if repo.commissions.has(id) else id
	man.martial = int(c.skills.get("sk_martial", 50))
	man.boldness = int(c.attributes.get("boldness", 50))
	return man

static func warrants(state: GameState, id: int) -> Array[BattleOrder]:
	var out: Array[BattleOrder] = []
	for token: String in state.battle_orders:
		var order: BattleOrder = state.battle_orders[token]
		if order.is_of(state, id):
			out.append(order.clone() as BattleOrder)
	return out

static func order_options(repo: DataRepository, state: GameState, battle: Battle, side: String, code: String) -> Array[BattleView.SideOrder]:
	var out: Array[BattleView.SideOrder] = []
	var actions := ActionSystem.new(repo)
	for kind: String in repo.battle_orders:
		if battle.conduct.tactics != null and kind in ["attack", "hold"] and BattleOrders.kind(battle, side) != "retreat":
			continue   # each unit's tactic says which; the side's order only turns back a retreat
		var row: Dictionary = repo.battle_orders[kind]
		var params := {"regiment": code, "battle_id": battle.id, "kind": kind,
			"request_id": "preview:%d:%s" % [battle.id, kind]}
		var req := ActionRequest.make("BATTLE_ORDER", params)
		var option := BattleView.SideOrder.new()
		option.id = kind
		option.label = DataRepository.authored(row, "label")
		option.regiment = code
		option.reserved_gold = BattleOrders.preview(repo, state, ActionValidators.battle_warrant(req, state)).reserved_gold
		option.courier_gold = ActionValidators.fee_for(repo, state, code)
		if option.courier_gold == 0 and option.reserved_gold == 0 and kind != "surrender":
			option.filing_gold = int(OrderCosts.gold_of(repo, "BATTLE_ORDER"))
		if kind == "inspire":
			option.cooldown_days = maxi(0, battle.side(side).inspire_cooldown - state.absolute_day())
		option.reason = actions.validate(req, state)
		option.effects_text = effect_text(kind, row)
		option.local = KingSystem.can_command(repo, state, code)
		out.append(option)
	return out

## One crown unit's task choices and ledger status on its battlefield; null off any.
## Opponents are named only (seen in contact); their strength stays with intel.
static func task_view(repo: DataRepository, state: GameState, code: String) -> TaskView:
	if state == null or not state.regiments.has(code) or ArmySystem.is_foe(state, code) \
			or ArmySystem.realm_of(repo, code, state) != repo.resolve_realm("player_realm"):
		return null
	for battle: Battle in state.battles:
		var side := BattleRules.side_of(battle, code)
		if side == "":
			continue
		var out := TaskView.new()
		out.battle_id = battle.id
		out.place = BattleSystem.place_label(repo, state, battle.town, battle.at())
		for task: String in repo.battle_behaviors:
			out.tasks.append(TaskView.Pick.new(task, _task_label(repo, task)))
		for enemy: String in battle.side("def" if side == "att" else "att").units:
			# Remote battlefield membership names a target; only royal observation can filter its live condition.
			if not local_unit(repo, state, enemy) or (Units.can_fight(repo, state, enemy) \
					and not Units.record(state, enemy).tie.captured):
				out.targets.append(TaskView.Pick.new(enemy, Units.label_of(repo, enemy, state, enemy)))
		var given: UnitTasks = state.unit_tasks.get(code, UnitTasks.new())
		var newest := -1
		for id in given.orders:
			var task := given.orders[id]
			if BattleSystem.canonical(state, task.request.battle_id) != battle.id:
				continue
			var row := _task_row(repo, state, task)
			if id == given.current_id:
				out.current = row
			elif task.status == UnitTask.PENDING:
				out.pending.append(row)
			elif task.status in [UnitTask.INVALID, UnitTask.SUPERSEDED] and task.sequence > newest:
				newest = task.sequence
				out.refused = row
		out.pending.sort_custom(func(a: TaskView.Task, b: TaskView.Task) -> bool: return a.sequence < b.sequence)
		return out
	return null

## A unit task's name as its mirrored cell (a message); the code of one the table lacks.
static func _task_label(repo: DataRepository, task: String) -> Variant:
	return DataRepository.label_of_code(repo.battle_behaviors, task)

static func _task_row(repo: DataRepository, state: GameState, task: UnitTask) -> TaskView.Task:
	var request := task.request
	var target := request.target_unit
	var formation: Dictionary = repo.battle_formations.get(request.formation, {})
	var row := TaskView.Task.new()
	row.id = request.id
	row.sequence = task.sequence
	row.status = task.status
	row.reason = task.reason
	row.task = Msg.make("battle.task.cancel") if request.task == "cancel" else _task_label(repo, request.task)
	row.target = "" if target == "" else Units.label_of(repo, target, state, target)
	row.formation = DataRepository.authored(formation, "label")
	return row

## The exact request and its validation using observable target condition:
## the refusal, the filing gold, the courier fee (none when local or joining a
## waiting courier) and whether it is delivered here. Task "cancel" cancels.
static func task_quote(repo: DataRepository, state: GameState, code: String, task: String,
		target := "", formation := "") -> TaskView.Quote:
	var quote := TaskView.Quote.new()
	var view := task_view(repo, state, code)
	if view == null:
		quote.reason = Msg.make("order.refused.unit_task_not_on_battlefield")
		return quote
	var given: UnitTasks = state.unit_tasks.get(code, UnitTasks.new())
	var params := {"request_id": "task-ui:%d:%s:%d" % [view.battle_id, code, given.issued_sequence + 1],
		"regiment": code, "battle_id": view.battle_id}
	var action := "BATTLE_TASK_CANCEL" if task == "cancel" else "BATTLE_TASK"
	if action == "BATTLE_TASK":
		params.merge({"task": task, "target_unit": target, "formation": formation})
	quote.request = ActionRequest.make(action, params)
	quote.reason = ActionSystem.new(repo).validate(ActionRequest.make(action, params), state, local_unit(repo, state, target))
	quote.filing_gold = int(OrderCosts.gold_of(repo, action))
	quote.courier_gold = ActionValidators.fee_for(repo, state, code)
	quote.local = KingSystem.can_command(repo, state, code)
	return quote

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
static func map_snapshot(repo: DataRepository, state: GameState, realm: String) -> BattleMapView:
	var out := BattleMapView.new()
	if state == null or state.battles.is_empty() or realm != repo.resolve_realm("player_realm"): return out
	var seen := Sighting.seen_foes(repo, state)
	for battle: Battle in state.battles:
		var meeting := BattleEnvoysView.meeting(repo, state, battle)
		if meeting != null:
			out.envoy_shows.append(meeting)
		# A foe the crown sees in a fought battle fights: one clip for all, so it never tells its order.
		if battle.rounds > 0:
			for side: String in BattleSystem.SIDES:
				for code: String in battle.side(side).units:
					if state.foes.has(code) and (Intel.dev_all or code in seen):
						out.map_units[code] = "ATTACK"
		for side: String in BattleSystem.SIDES:
			var own: Array[String] = []
			for code: String in battle.side(side).units:
				if state.regiments.has(code) and ArmySystem.realm_of(repo, code, state) == realm:
					own.append(code)
			if own.is_empty(): continue
			out.fields.append(__site(repo, state, battle, seen))
			var action := BattleOrders.kind(battle, side)
			for code: String in own:
				var clip := "GARRISON"
				if battle.rounds > 0:
					clip = "ATTACK" if action == "attack" else "DEFEND"
				out.map_units[code] = clip
			var id := battle.id
			var show := __duel_show(state, battle)
			if show != null and not out.duel_shows.any(func(had: BattleMapView.DuelShow) -> bool: return had.key == show.key):
				out.duel_shows.append(show)
			if "red_flag" in BattleRules.legal_actions(repo, state, id, side):
				out.battle_signals.append(__flag(id, side, "refusal", own[0]))
			if battle.rounds == 0:
				var herald := ""
				var other := "def" if side == "att" else "att"
				for code: String in own:
					for target: String in battle.side(other).units:
						if BattleRules.binds(battle, "herald_safety", "protect", state.absolute_day(), [code], target):
							herald = code
							break
					if herald != "": break
				if herald != "":
					out.battle_signals.append(__flag(id, side, "herald", herald))
	return out

static func __site(repo: DataRepository, state: GameState, battle: Battle, seen: Array) -> BattleMapView.Site:
	var site := BattleMapView.Site.new()
	site.id = battle.id
	site.place = BattleSystem.place_label(repo, state, battle.town, battle.at())
	site.at_pack = ArmyRoute.metres_to_pack(repo, battle.at())
	site.units.assign((battle.att.units + battle.def.units).filter(func(code: String) -> bool:
		return not ArmySystem.is_foe(state, code) or Intel.dev_all or code in seen))
	return site

## The duel to be played over `battle`: the one fought today, before any round; null for none.
static func __duel_show(state: GameState, battle: Battle) -> BattleMapView.DuelShow:
	var rites := battle.talk.rites as Dictionary
	var duel: Dictionary = rites.get("duel", {})
	if battle.rounds != 0 or int(rites.get("day", -1)) != state.absolute_day() or String(duel.get("winner", "")) == "":
		return null
	var show := BattleMapView.DuelShow.new()
	show.key = "duel:%d" % battle.id
	show.crown_code = String(duel["crown_code"])
	show.enemy_code = String(duel["enemy_code"])
	show.crown_side = BattleParley.crown_side(state, battle)
	show.winner = String(duel["winner"])
	show.fate = String(duel["fate"])
	show.passes = int(duel["passes"])
	return show

static func __flag(id: int, side: String, kind: String, code: String) -> BattleMapView.Flag:
	var flag := BattleMapView.Flag.new()
	flag.key = "%d:%s:%s" % [id, side, kind]
	flag.kind = kind
	flag.unit_code = code
	return flag

## Whether the king sees unit `code` with his own eyes: he is by it, or it is his and he is at the
## battle it fights in.
static func local_unit(repo: DataRepository, state: GameState, code: String) -> bool:
	var unit := Units.record_or_start(repo, state, code)
	return unit != null and (Units.within(KingSystem.position(state),
		unit.at(), int(repo.bal("king_command_radius_m")))
		or KingSystem.attends_battle_of(repo, state, code))

## Copied observations travel with a report. Reading an own holder is not delivery.
static func custody_observations(repo: DataRepository, state: GameState, realm: String,
		battle_id := -1) -> Array[KingReport.CustodyReading]:
	var out: Array[KingReport.CustodyReading] = []
	var batches: Array[PrisonerBatch] = []
	var observed_day := state.absolute_day()
	if battle_id < 0:
		batches.assign(state.prisoner_batches.values())
	else:
		var told: Array[BattleReport.Custody] = []
		var record: BattleRecord = state.battle_records.get(str(battle_id))
		if record != null and record.holds("custody"):
			told = record.custody
			observed_day = record.end_day
		else:
			told = BattleReport.custody_batches(repo, state, battle_id)
		batches.assign(told)
	batches.sort_custom(func(a: PrisonerBatch, b: PrisonerBatch) -> bool: return a.id < b.id)
	for batch in batches:
		var holder := batch.holder_code
		var holder_realm := ArmySystem.realm_of(repo, holder, state) if holder != "" else ""
		var told_of := batch as BattleReport.Custody
		if holder_realm != realm and batch.origin_realm != realm and not (told_of != null and realm in told_of.previous_holder_realms) \
				and not local_unit(repo, state, holder):
			continue
		var reading := KingReport.CustodyReading.new()
		reading.id = batch.id
		reading.holder_code = holder
		reading.holder_label = Units.label_of(repo, holder, state, holder) if holder != "" else Msg.make("battle.prisoner.released")
		reading.holder_realm = holder_realm
		reading.holder_realm_label = repo.realm_label(holder_realm) if holder_realm != "" else ""
		reading.captor_code = batch.captor_code
		reading.origin_realm = batch.origin_realm
		reading.origin_label = repo.realm_label(batch.origin_realm)
		reading.count = batch.held()
		reading.commoners = batch.commoners
		reading.nobles = batch.nobles
		reading.wounded_count = batch.wounded_subset
		for person in batch.named_ids:
			var character: Character = state.characters.get(person) as Character
			if person == "you" or (character != null and character.category == "player"): continue
			var named := BattleRecord.Named.new()
			named.id = person
			named.name = Msg.person(person)
			reading.named.append(named)
		reading.battle_id = batch.battle_id
		reading.historical_count = batch.initial_count
		reading.released_count = batch.released_count
		reading.observed_day = observed_day
		reading.reason = batch.reason
		out.append(reading)
	return out

static func prisoner_view(repo: DataRepository, state: GameState, realm: String) -> PrisonerView:
	var known: Dictionary[String, KingReport.CustodyReading] = {}
	for report in state.king_state.battle_reports:
		for row in report.custody:
			if not known.has(row.id) or row.observed_day > known[row.id].observed_day:
				known[row.id] = row.clone() as KingReport.CustodyReading
	# Only a local fulfillment or a received receipt updates remote custody.
	for proposal: PrisonerProposal in __known_settlements(state, realm):
		for some in proposal.result.civilians:
			if not known.has(some.batch_id) or some.released_total <= known[some.batch_id].released_count:
				continue
			var row := known[some.batch_id]
			row.count = some.remaining_count
			row.released_count = some.released_total
			row.wounded_count = some.remaining_wounded
			row.named.assign(row.named.filter(func(person: BattleRecord.Named) -> bool: return not person.id in some.named_ids))
	for row in custody_observations(repo, state, realm):
		var observing := row.holder_code if row.holder_code != "" else row.captor_code
		if not local_unit(repo, state, observing): continue
		row.current_verified = true
		known[row.id] = row
	# A holder gone from the roster, a militia sent home, is never near the king again: its town tells who has them now.
	for row: KingReport.CustodyReading in known.values():
		if row.holder_code == "" or Units.row(repo, row.holder_code, state) != null: continue
		var batch: PrisonerBatch = state.prisoner_batches[row.id]
		row.holder_code = batch.holder_code
		var holder := Units.row(repo, row.holder_code, state)
		row.holder_label = holder.label if holder != null else Msg.make("battle.prisoner.released")
		row.count = batch.held()
	var out := PrisonerView.new()
	out.player_realm = realm
	var ids := known.keys()
	ids.sort()
	for id: String in ids:
		var row := known[id]
		out.current_count += row.count
		out.historical_captured += row.historical_count
		if row.count > 0: out.batches.append(row)
	for id: String in state.prisoner_proposals:
		var proposal: PrisonerProposal = state.prisoner_proposals[id]
		if realm in proposal.frozen.required_parties:
			out.proposals.append(__proposal_view(repo, state, proposal, id))
	var next := state.prisoner_proposals.size() + 1
	while state.prisoner_proposals.has("prisoner-ui:%d" % next): next += 1
	out.next_proposal_id = "prisoner-ui:%d" % next
	for code: String in repo.kingdoms:
		out.realm_labels[code] = repo.realm_label(code)
	return out


static func __proposal_view(repo: DataRepository, state: GameState, proposal: PrisonerProposal,
		id: String) -> PrisonerView.Proposal:
	var visible := PrisonerCommunications.projection(state, id)
	var out := PrisonerView.Proposal.new()
	out.id = id
	out.status = visible.status
	out.reason = visible.reason
	out.request = proposal.request.clone() as PrisonerProposal.Terms
	out.required_parties = proposal.frozen.required_parties.duplicate()
	out.consents.assign(visible.consents)
	if proposal.valuation != null:
		out.valuation = proposal.valuation.clone() as PrisonerProposal.Valuation
	if visible.result == null:
		return out
	out.result = visible.result.clone() as PrisonerProposal.Settlement
	for payment in out.result.payments:
		var holder := Units.row(repo, payment.holder_code, state)
		out.holder_labels[payment.holder_code] = holder.label if holder != null else Msg.make("battle.prisoner.holding")
	return out

## Shared by the map's regiment card and the military panel: remote live losses are private.
static func awaits_report(repo: DataRepository, state: GameState, code: String) -> bool:
	if state == null or local_unit(repo, state, code): return false
	for battle: Battle in state.battles:
		for side: String in BattleSystem.SIDES:
			if code in battle.side(side).units: return true
	for record: BattleRecord in state.battle_records.values():
		var involved := false
		for row in record.participants:
			if row.code == code: involved = true
		if not involved: continue
		var received := false
		for report in state.king_state.battle_reports:
			if report.details != null and report.details.battle_id == record.battle_id: received = true
		if not received: return true
	return false

## What the king knows of `code`: how it stands, or, while its report has not come, the last
## reading he has of it; null for none.
static func known_unit(repo: DataRepository, state: GameState, code: String) -> KingReport.UnitReading:
	var entry := Units.record_or_start(repo, state, code)
	if not awaits_report(repo, state, code):
		var now := KingReport.UnitReading.new()
		now.fit = MilitaryRoster.fit(state, code)
		now.wounded = MilitaryRoster.living(state, code) - now.fit
		now.morale = entry.morale if entry != null else 0
		now.supplies = entry.supplies if entry != null else 0
		now.day = state.absolute_day()
		return now
	var known: KingReport.UnitReading = null
	for report in state.king_state.battle_reports:
		var reading: KingReport.UnitReading = report.unit_readings.get(code)
		if reading != null and (known == null or reading.day > known.day):
			known = reading.clone() as KingReport.UnitReading
	return known
