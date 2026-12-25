class_name BattleEvents
extends RefCounted
## Kernel journal, never a view model. Empty event_id is a saved no-event day.

## A battle's event of the day; `event` once it is answered.
class Offer:
	extends Progress

	var event: BattleEvent = null


## The king's or a commander's choice; `receipt` says what it did.
class Reply:
	extends DecisionReply

	var receipt: BattleEvent.Receipt = null


## What an event would come from: a unit, its side and, for food, the supplies.
class Trigger:
	var unit := ""
	var side := ""
	var food_source := ""



static func offer(repo: DataRepository, state: GameState, battle_id: int) -> Offer:
	var event := _offer_record(repo, state, battle_id)
	if event == null:
		return Offer.new(Progress.NONE)
	if event.selected == "" and event.authority == "commander":
		var choice := commander_choice(repo, state, event)
		var result := choose(repo, state, event.token, choice)
		if result.status != DecisionReply.ACCEPTED:
			return Offer.new(Progress.NONE)
		event = state.battle_events[event.token]
	if event.selected == "":
		return Offer.new(Progress.BLOCKED, event.to_dict())
	var told := Offer.new()
	told.event = event
	return told


## The event of `battle_id` today, or an unanswered one; null when there is none.
static func _offer_record(repo: DataRepository, state: GameState, battle_id: int) -> BattleEvent:
	var battle := BattleSystem.edit_by_id(state, battle_id)
	if battle == null:
		return null
	# A local unresolved offer survives a new day and the king's departure.
	for saved: BattleEvent in state.battle_events.values():
		if saved.battle_id == battle_id and saved.event_id != "" and saved.selected == "":
			return saved
	var token := "battle-event:%d:%d" % [battle_id, state.absolute_day()]
	# a merged-in battle's offer for today (BattleMerge re-pointed it here) is today's check
	for saved: BattleEvent in state.battle_events.values():
		if saved.battle_id == battle_id and saved.day == state.absolute_day() and saved.token != token:
			return saved if saved.event_id != "" else null
	if state.battle_events.has(token):
		var saved := state.battle_events[token]
		return saved if saved.event_id != "" else null
	var record := BattleEvent.new()
	record.token = token
	record.kind = BattleEvent.KIND
	record.battle_id = battle_id
	record.day = state.absolute_day()
	record.of_round = battle.rounds
	state.battle_events[token] = record
	var check := Battle.Check.new()
	check.token = token
	battle.happenings.event_checks[str(state.absolute_day())] = check
	if not __due(repo, state, battle):
		return null
	var candidates: Array[Dictionary] = []
	var ids := repo.battle_events.keys()
	ids.sort()
	for id: String in ids:
		var row: Dictionary = repo.battle_events[id]
		var cooling := false
		for previous: BattleEvent in state.battle_events.values():
			if previous.battle_id == battle_id and previous.event_id == id \
					and state.absolute_day() - previous.day < int(row["cooldown_days"]):
				cooling = true
		if cooling:
			continue
		var trigger := _trigger(repo, state, battle, row)
		if trigger != null:
			candidates.append({"row": row, "trigger": trigger})
	if candidates.is_empty():
		return null
	# One shared-stream draw picks both occurrence and weighted event.
	var total := 0
	for candidate: Dictionary in candidates:
		total += int(candidate.row.weight)
	var draw := state.rng.randi_range(0, total * 1000 - 1)
	record.draw = draw
	check.draw = draw
	var cursor := 0
	for candidate: Dictionary in candidates:
		var row: Dictionary = candidate.row
		var band := int(row.weight) * 1000
		if draw < cursor + band:
			if draw - cursor >= int(row.weight) * int(row.chance_permille):
				return null
			var trigger: Trigger = candidate.trigger
			record.unit = trigger.unit
			record.side = trigger.side
			record.food_source = trigger.food_source
			record.event_id = row.event_id
			record.phase = row.phase
			check.event_id = row.event_id
			break
		cursor += band
	record.known_context = BattleEvent.Known.new()
	record.known_context.morale = state.regiments[record.unit].morale
	StateRecord.load_table(StateRecord.save_table(state.sightings), record.known_context.observations)
	record.authority = "king" if KingSystem.present(repo, state, battle_id) else "commander"
	record.commander_id = UnitRoster.commander_of(state, record.unit)
	for option in choices_for(repo, state, record):
		if option.legal:
			record.choices.append(option.id)
	if record.choices.is_empty():
		record.event_id = ""
		return null
	return record


## Whether `battle` may have an event today: fewer than `battle_event_max` so far, those of a battle
## merged into it included, and `battle_event_gap_rounds` rounds fought since the last. A day that
## may not have one draws nothing.
static func __due(repo: DataRepository, state: GameState, battle: Battle) -> bool:
	var had := 0
	for event: BattleEvent in state.battle_events.values():
		if event.battle_id != battle.id or event.event_id == "":
			continue
		had += 1
		if __rounds_since(state, battle, event) < int(repo.bal("battle_event_gap_rounds")):
			return false
	return had < int(repo.bal("battle_event_max"))


## An event saved without its round is counted by its days: a battle fights at most a round a day.
static func __rounds_since(state: GameState, battle: Battle, event: BattleEvent) -> int:
	if event.of_round >= 0:
		return battle.rounds - event.of_round
	return state.absolute_day() - event.day


static func choices_for(repo: DataRepository, state: GameState, event: BattleEvent) -> Array[DecisionView.Option]:
	var out: Array[DecisionView.Option] = []
	var battle := BattleSystem.battle_by_id(state, event.battle_id)
	var unit := event.unit
	var target_present: bool = battle != null and unit in battle.side(event.side).units \
		and state.regiments.has(unit) and not state.regiments[unit].tie.captured
	for row: Dictionary in repo.battle_event_choices:
		if row.event_id != event.event_id:
			continue
		if row.effect == "report" and target_present:
			continue
		if row.effect != "report" and not target_present:
			continue
		var command_refusal := Msg.ok()
		if row.effect == "charge":
			command_refusal = BattleOrders.refusal(repo, state, BattleOrder.Request.new(event.token,
				event.battle_id, event.side, "attack", 0, {"regiment": unit}))
		var reason: Variant = ""
		if row.effect == "report":
			pass
		elif not target_present:
			reason = Msg.make("battle.choice.unit_gone")
		elif not Msg.is_ok(command_refusal):
			reason = command_refusal
		elif not String(row.action) in BattleRules.legal_actions(repo, state, battle.id, event.side) \
				or (row.action == "charge" and not "attack" in BattleRules.legal_actions(repo, state, battle.id, event.side)):
			reason = Msg.make("battle.choice.barred")
		elif event.event_id == "ev_33" and (not event.unit in battle.happenings.event_reinforcements or event.unit in battle.happenings.event_reinforcements_consumed):
			reason = Msg.make("battle.choice.reinforcement_spent")
		elif int(row.gold) > BattleOrders.available_gold(state):
			reason = Msg.make("battle.choice.no_gold")
		elif row.effect == "commit" and event.event_id != "ev_33" and _reserves(repo, state, battle, event.side).is_empty():
			reason = Msg.make("battle.choice.no_reserve")
		elif row.effect in ["collect", "destroy"] and not _can_take_food(repo, state, battle, event.side, unit, event.food_source):
			reason = Msg.make("battle.choice.food_gone")
		var option := DecisionView.Option.new()
		option.id = String(row.choice_id)
		option.label = DataRepository.authored(row, "label")
		option.gold = int(row.gold)
		option.reason = reason
		option.effects_text = DataRepository.authored(row, "effects_text")
		option.legal = Msg.is_ok(reason)
		out.append(option)
	return out


## A choice's label; its code for one the event's rows lack.
static func choice_label(repo: DataRepository, event_id: String, choice: String) -> Variant:
	for row: Dictionary in repo.battle_event_choices:
		if String(row.event_id) == event_id and String(row.choice_id) == choice:
			return DataRepository.authored(row, "label")
	return choice


static func choose(repo: DataRepository, state: GameState, token: String, choice: String) -> Reply:
	if not state.battle_events.has(token) or state.battle_events[token].event_id == "":
		return Reply.new(DecisionReply.STALE)
	if state.battle_events[token].selected != "":
		var again := Reply.new(DecisionReply.DUPLICATE)
		var had := state.battle_events[token].receipt
		again.receipt = had.clone() as BattleEvent.Receipt if had != null else null
		return again
	var legal := false
	for option in choices_for(repo, state, state.battle_events[token]):
		if option.id == choice:
			if not option.legal:
				return Reply.new(DecisionReply.INVALID, option.reason)
			legal = true
	if not legal:
		return Reply.new(DecisionReply.INVALID, Msg.make("battle.choice.not_this_event"))
	var event := BattleEvent.edit_of(state, token)
	var row: Dictionary = {}
	for candidate: Dictionary in repo.battle_event_choices:
		if candidate.event_id == event.event_id and candidate.choice_id == choice:
			row = candidate
	var battle := BattleSystem.edit_by_id(state, event.battle_id)
	var effects: Array[BattleEvent.Deed] = []
	var reason: Variant = DataRepository.authored(row, "reason")
	if int(row.gold) > 0:
		Purses.move(state, "treasury", -int(row.gold), reason, true)
		effects.append(__moved("", "treasury", -int(row.gold), reason))
	var unit := event.unit
	if int(row.morale) != 0:
		var entry := Regiment.edit_of(state, unit)
		var before := entry.morale
		entry.morale = clampi(before + int(row.morale), 0, 100)
		effects.append(__moved(unit, "morale", entry.morale - before, reason))
	if int(row.power_permille) != 1000 or row.effect == "charge":
		var modifier := Battle.Modifier.new()
		modifier.token = token
		modifier.unit = unit
		modifier.until_day = state.absolute_day() + int(row.duration_days) - 1
		modifier.permille = int(row.power_permille)
		modifier.exposure_permille = 1000 + int(row.amount) if row.effect == "charge" else 1000
		modifier.reason = reason
		battle.happenings.event_modifiers.append(modifier)
	_apply_special(repo, state, battle, event, row, effects)
	event.selected = choice
	if event.authority == "king":
		event.reason = reason
	else:
		var chose := {"choice": DataRepository.authored(row, "label"), "reason": reason}
		if event.commander_id == "":
			event.reason = Msg.make("battle.reason.unit_chose", chose)
		else:
			chose["character"] = event.commander_id
			event.reason = Msg.make("battle.reason.commander_chose", chose)
	event.received_day = state.absolute_day() if event.authority == "king" else -1
	var receipt := BattleEvent.Receipt.new()
	receipt.choice = choice
	receipt.reason = event.reason
	receipt.effects = effects
	receipt.day = state.absolute_day()
	event.receipt = receipt
	var reply := Reply.new()
	reply.receipt = receipt.clone() as BattleEvent.Receipt
	return reply


static func __moved(unit: String, metric: String, delta: int, why: Variant) -> BattleEvent.Deed:
	var deed := BattleEvent.Deed.new(unit, why)
	deed.metric = metric
	deed.delta = delta
	return deed


## Scores use the affected unit's real commander and own observable conditions only.
static func commander_choice(repo: DataRepository, state: GameState, event: BattleEvent) -> String:
	var character: Character = state.characters.get(UnitRoster.commander_of(state, event.unit)) as Character
	var best := ""
	var best_score := -2147483648
	var options := choices_for(repo, state, event)
	options.sort_custom(func(a: DecisionView.Option, b: DecisionView.Option) -> bool: return a.id < b.id)
	for option in options:
		if not option.legal:
			continue
		for row: Dictionary in repo.battle_event_choices:
			if row.event_id != event.event_id or row.choice_id != option.id:
				continue
			var morale := event.known_context.morale if event.known_context != null else 100
			var score := int(row.score) + int(row.morale) * (100 - morale)
			if character != null:
				score += int(row.boldness) * int(character.attributes.get("boldness", 0))
				score += int(row.compassion) * int(character.attributes.get("compassion", 0))
				score += int(row.martial) * int(character.skills.get("sk_martial", 0))
			if score > best_score:
				best_score = score
				best = option.id
	return best


static func factors(state: GameState, battle: Battle, unit: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for modifier in battle.happenings.event_modifiers:
		if modifier.unit == unit and modifier.until_day >= state.absolute_day():
			out.append({"source": modifier.token, "category": "action", "permille": modifier.permille, "reason": modifier.reason})
	return out


static func _trigger(repo: DataRepository, state: GameState, battle: Battle, row: Dictionary) -> Trigger:
	for side: String in BattleSystem.SIDES:
		var codes: Array = battle.side(side).codes()
		codes.sort()
		for code: String in codes:
			if not state.regiments.has(code) or ArmySystem.fit_count(repo, state, code) <= 0 \
					or battle.flight.broken.has(code):   # nobody leads a unit that broke
				continue
			var entry: Regiment = state.regiments[code]
			var matches := false
			match String(row.trigger):
				"flank":
					matches = entry.morale <= int(row.threshold) or bool(BattleFormation.context(repo, state, battle, side).flanked)
				"nobles":
					matches = battle.rounds > 0 and __horse_in_line(repo, state, battle, code) \
						and int(MilitaryQuality.profile(repo, state, code).fit_by_identity.noble) >= int(row.threshold)
				"reinforcements":
					matches = code in battle.happenings.event_reinforcements and not code in battle.happenings.event_reinforcements_consumed
				"wounded":
					matches = BattleOrders.kind(battle, side) == "retreat" and ArmySystem.wounded_count(repo, state, code) >= int(row.threshold) and entry.order == "march" and not ArmyRoute.path_of(entry).is_empty()
				"supplies":
					matches = not _food_source(repo, state, battle, side, code).is_empty()
				"tunnel":
					# The siege's engineering owns the real trigger; a field battle never invents one.
					matches = false
			if matches:
				var out := Trigger.new()
				out.unit = code
				out.side = side
				if row.trigger == "supplies":
					out.food_source = _food_source(repo, state, battle, side, code)
				return out
	return null


## Whether `code` is horse that could charge: it stands formed in its cell and is not leaving. A
## storm of a town has no cells, so nobody charges there.
static func __horse_in_line(repo: DataRepository, state: GameState, battle: Battle, code: String) -> bool:
	return BattleCharge.mounted_share(repo, state, code) >= int(repo.bal("battle_context_arm_threshold_permille")) \
		and not BattleLines.cell_of(battle, code).is_empty() and BattleDeployment.formed(battle, code) \
		and not BattleEngagement.leaving(state, battle, code)


static func _reserves(repo: DataRepository, state: GameState, battle: Battle, side: String) -> Array[String]:
	var out: Array[String] = []
	for code: String in battle.side(side).units:
		if state.regiments.has(code) and battle.ground.reserves.has(code) and ArmySystem.fit_count(repo, state, code) > 0:
			out.append(code)
	out.sort()
	return out


static func _food_source(repo: DataRepository, state: GameState, battle: Battle, side: String, unit: String) -> String:
	var ids: Array = battle.flight.abandoned_supplies.keys()
	ids.sort()
	for id: String in ids:
		var cache: Dictionary = battle.flight.abandoned_supplies[id]
		if cache.side == side or int(cache.amount) <= 0:
			continue
		if _can_take_food(repo, state, battle, side, unit, id):
			return id
	return ""


static func _can_take_food(repo: DataRepository, state: GameState, battle: Battle, side: String, unit: String,
		source: String) -> bool:
	var cache: Dictionary = battle.flight.abandoned_supplies.get(source, {})
	if cache.is_empty() or int(cache.amount) <= 0:
		return false
	if not "pursue" in BattleRules.legal_actions(repo, state, battle.id, side):
		return false
	var at := Units.at_m(repo, state, unit)
	var place := Vector2i(int(cache.x_m), int(cache.y_m))
	return Units.within(at, place, int(repo.bal("battle_event_capture_reach_m")))


static func _apply_special(repo: DataRepository, state: GameState, battle: Battle, event: BattleEvent, row: Dictionary,
		effects: Array[BattleEvent.Deed]) -> void:
	var unit := event.unit
	var reason: Variant = DataRepository.authored(row, "reason")
	match String(row.effect):
		"report":
			var noted := BattleEvent.Deed.new(unit, reason)
			noted.cancelled = true
			effects.append(noted)
		"hold", "organize", "charge":
			var current := BattleOrders.kind(battle, event.side)
			if row.effect != "organize" or not current in BattleRules.legal_actions(repo, state, battle.id, event.side):
				battle.side(event.side).order = Battle.Order.new("attack" if row.effect == "charge" else "hold", reason)
			if row.effect == "organize":
				var person: Character = state.characters.get(event.commander_id) as Character
				if person != null and int(person.attributes.get("vanity", 0)) > int(repo.bal("battle_event_vanity_threshold")):
					person.change_opinion(int(repo.bal("battle_event_refused_charge_opinion")), reason, state.tick)
		"reserve":
			battle.ground.reserves[unit] = {"since_day": state.absolute_day(), "reason": reason}
			_consume_reinforcement(battle, unit)
			var held := BattleEvent.Deed.new(unit, reason)
			held.reserve = true
			effects.append(held)
		"commit":
			var reserves := _reserves(repo, state, battle, event.side)
			var committed := unit if event.event_id == "ev_33" else (reserves[0] if not reserves.is_empty() else "")
			if committed != "":
				battle.ground.reserves.erase(committed)
				_consume_reinforcement(battle, committed)
				var sent := BattleEvent.Deed.new(committed, reason)
				sent.reserve = false
				effects.append(sent)
		"collect", "destroy":
			var cache: Dictionary = battle.flight.abandoned_supplies[event.food_source]
			var taken := mini(int(cache.amount), int(row.amount))
			if row.effect == "collect":
				var reg := Units.row(repo, unit, state)
				var capacity := ArmyStores.max_units(repo, ArmyStores.supply_use(repo, reg, state))
				taken = mini(taken, maxi(0, capacity - state.regiments[unit].supplies))
				var held := Regiment.edit_of(state, unit)
				held.supplies += taken
			cache.amount = int(cache.amount) - taken
			var food := __moved(unit, "supplies", taken if row.effect == "collect" else 0, reason)
			food.cache_delta = -taken
			food.destroyed = taken if row.effect == "destroy" else 0
			effects.append(food)
		"escort", "wait":
			CampSystem.request_departure(state, unit, state.absolute_day() + int(row.duration_days), true)
			var march_after := state.absolute_day() + int(row.duration_days) + 1
			Regiment.edit_of(state, unit).event_march_after = march_after
			var waits := BattleEvent.Deed.new(unit, reason)
			waits.march_after = march_after
			effects.append(waits)


static func _consume_reinforcement(battle: Battle, unit: String) -> void:
	if not unit in battle.happenings.event_reinforcements_consumed:
		battle.happenings.event_reinforcements_consumed.append(unit)


## Called only at local observation or physical report arrival. Payload stays frozen.
static func receive_report(state: GameState, payload: KingReport) -> void:
	var key := "%d:%d" % [payload.battle_id, payload.day]
	for prior in state.king_state.battle_reports:
		if prior.key == key:
			return
	var received := payload.clone() as KingReport
	received.key = key
	received.received_day = state.absolute_day()
	received.keep("received_day")
	King.edit_of(state).battle_reports.append(received)
	for token in payload.event_tokens:
		if state.battle_events.has(token):
			BattleEvent.edit_of(state, token).received_day = state.absolute_day()
