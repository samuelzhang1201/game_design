class_name WarDrafts
extends RefCounted
## The WAR ROOM's drafts:
## an order pencilled on the table — no fee, no courier — until the council's
## resolutions are sealed (WarDrafts.deploy). One per regiment, the newest
## replacing the last (WarDraft, GameState.war_drafts). A real
## order given the regiment elsewhere sets its draft aside (ActionSystem).


## One draft as it would be sealed now. `draft` is the state's own: read it, never write it.
class Line:
	var code := ""
	var draft: WarDraft
	var days := 0                     ## the courier's ride and the march; 0 for a halt
	var gold := 0                     ## what its orders spend; 0 when refused
	var refusal: Dictionary = Msg.ok()  ## why it would not run; Msg.ok() when it would

	func _init(of_code: String, of_draft: WarDraft) -> void:
		code = of_code
		draft = of_draft


## The resolutions as they would be sealed now, in code order.
class Review:
	var lines: Array[Line] = []
	var total := 0


## What became of orders given to several regiments at once.
class Outcome:
	var done: Array[String] = []
	var refused: Dictionary[String, Dictionary] = {}   ## code -> why, a message


## Pencils `draft` for `code`, in place of the one it had.
static func plant(state: GameState, code: String, draft: WarDraft) -> void:
	var own := draft.clone()
	own.date(state)
	state.war_drafts[code] = own


## Puts drafts back (the room's undo): each code's draft, or none for null.
static func restore(state: GameState, drafts: Dictionary[String, WarDraft]) -> void:
	for code in drafts:
		if drafts[code] == null:
			state.war_drafts.erase(code)
		else:
			state.war_drafts[code] = drafts[code].clone()


static func strike(state: GameState, code: String) -> bool:
	return state.war_drafts.erase(code)


static func any(state: GameState) -> bool:
	return not state.war_drafts.is_empty()


static func codes(state: GameState) -> Array:
	var out: Array = state.war_drafts.keys()
	out.sort()
	return out


## The draft of `code`, null for none.
static func of(state: GameState, code: String) -> WarDraft:
	return state.war_drafts.get(code)


## The resolutions as they would be sealed now. The gold is MEASURED, not summed from tables:
## the orders run on ONE quiet copy of the state, each line spending before the next is
## weighed, so the review and the seal agree on a paused clock; a line
## `actions` refuses (the chest included: the order and its courier) spends
## nothing. The live state is not touched. No words: the war room writes them.
static func review(repo: DataRepository, state: GameState, actions: ActionSystem) -> Review:
	var out := Review.new()
	var sim := StateTx.trial(state)   # a what-if: never committed
	for code: String in codes(state):
		var d := of(state, code)
		# a march draft may carry a new load: its order runs first, the line its
		# gold and the march's
		var reqs := orders_of(repo, state, code, d)
		# each order weighed after the one before it has spent; a draft of two
		# runs on its own copy, kept only when both pass (nothing half-spent)
		var trial := sim if reqs.size() == 1 else StateTx.trial(sim)
		var chest := float(trial.metrics.get("treasury", 0.0))
		var refusal := Msg.ok()
		trial.war_drafts.erase(code)
		for r: ActionRequest in reqs:
			refusal = actions.validate(r, trial)
			if not Msg.is_ok(refusal):
				break
			actions.execute(r, trial)
		var line := Line.new(code, d)
		line.refusal = refusal
		if Msg.is_ok(refusal):
			sim = trial
			line.gold = int(round(chest - float(sim.metrics.get("treasury", 0.0))))
			out.total += line.gold
		if d.is_march():
			line.days = CourierSystem.arrival_days(repo, state, code, d.dest_px(repo), Vector2(-1, -1), -1,
				Array(d.waypoints_px(repo)), d.carry_days)
		out.lines.append(line)
	return out


## Seal and send: every draft the review passes runs as its real order through
## `actions`, in code order — a courier and a fee each; one the review refuses, or whose
## order is refused on the live state, stays a draft with its reason. A draft is struck
## BEFORE its order runs, so ActionSystem's set-aside note never fires for its own
## deploy.
static func deploy(repo: DataRepository, state: GameState, actions: ActionSystem) -> Outcome:
	var out := Outcome.new()
	for line in review(repo, state, actions).lines:
		var code := line.code
		var d := line.draft
		var why := line.refusal
		if Msg.is_ok(why):
			state.war_drafts.erase(code)
			for r: ActionRequest in orders_of(repo, state, code, d):
				why = actions.validate(r, state)
				if not Msg.is_ok(why):
					break
				actions.execute(r, state)
			if Msg.is_ok(why):
				out.done.append(code)
				continue
		state.war_drafts[code] = d
		WarDraft.edit_of(state, code).refuse(why)
		out.refused[code] = why
	return out


## Every real order `draft` stands for, given to `code`, in the order they run: the supply
## point (SUPPLY_POINT_SET, only for a town its line does not draw on
## already), the load (SUPPLY_CARRY_SET, only when it changes the
## regiment's), the march or the halt, then the stance — one courier carrying
## all of them to the regiment (CourierSystem.joinable).
static func orders_of(repo: DataRepository, state: GameState, code: String, draft: WarDraft) -> Array[ActionRequest]:
	var out: Array[ActionRequest] = []
	if draft.is_march() and draft.supply_town != "" and SupplyLines.town_of(state, code) != draft.supply_town:
		# the warrant rides with the march's courier to the column
		out.append(ActionRequest.make("SUPPLY_POINT_SET", {"regiment": code, "town": draft.supply_town,
			"rate": draft.supply_rate, "with_column": true}))
	if draft.is_march() and draft.carry_days >= 0 \
			and draft.carry_days != ArmyStores.carry_of(repo, Units.record_or_start(repo, state, code)):
		out.append(ActionRequest.make("SUPPLY_CARRY_SET", {"regiment": code, "days": draft.carry_days}))
	out.append(__march_or_halt(repo, code, draft))
	# the hold rides the same courier, taken where the march arrives; a halt's at once
	if draft.hold != null:
		var params := {"regiment": code, "stance": draft.hold.stance, "facing": draft.hold.facing}
		if draft.is_march():
			params["on_arrival"] = true
		out.append(ActionRequest.make("ARMY_STANCE", params))
	return out


static func __march_or_halt(repo: DataRepository, code: String, draft: WarDraft) -> ActionRequest:
	if not draft.is_march():
		return ActionRequest.make("ARMY_GARRISON", {"regiment": code})
	var to := draft.dest_px(repo)
	var params := {"regiment": code, "x": to.x, "y": to.y}
	if not draft.waypoints_m.is_empty():
		params["waypoints"] = Array(draft.waypoints_px(repo)).map(func(w: Vector2) -> Array: return [w.x, w.y])
	return ActionRequest.make("ARMY_MARCH", params)
