class_name WarDrafts
extends RefCounted
## The WAR ROOM's drafts:
## an order pencilled on the table — no fee, no courier — until the council's
## resolutions are sealed (WarDrafts.deploy). One per regiment, the newest
## replacing the last (WarDraft, GameState.war_drafts). A real
## order given the regiment elsewhere sets its draft aside (ActionSystem).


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


## The resolutions as they would be sealed now, in code order. Each line: {code, order,
## dest_px (a march's target, else (-1, -1)), days, gold, refusal (a Msg; Msg.ok() when
## it would run), supply_town (a burg code or ""), hold_facing (a front's facing in
## degrees, else -1)}; plus the total. The gold is MEASURED, not summed from tables:
## the orders run on ONE quiet copy of the state, each line spending before the next is
## weighed, so the review and the seal agree on a paused clock; a line
## `actions` refuses (the chest included: the order and its courier) spends
## nothing. The live state is not touched. No words: the war room writes them.
static func review(repo: DataRepository, state: GameState, actions: ActionSystem) -> Dictionary:
	var lines: Array = []
	var total := 0
	var sim := StateTx.trial(state)   # a what-if: never committed
	for code: String in codes(state):
		var d := of(state, code)
		# a march draft may carry a new load: its order runs first, the line its
		# gold and the march's
		var reqs := d.orders(repo, state, code)
		var req: ActionRequest = reqs.back()
		for r: ActionRequest in reqs:   # the march, when a front's stance rides behind it
			if r.action_code == "ARMY_MARCH":
				req = r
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
		var gold := 0
		if Msg.is_ok(refusal):
			sim = trial
			gold = int(round(chest - float(sim.metrics.get("treasury", 0.0))))
			total += gold
		var dest := Vector2(-1, -1)
		var days := 0
		if req.action_code == "ARMY_MARCH":
			dest = d.dest_px(repo)
			days = CourierSystem.arrival_days(repo, state, code, dest, Vector2(-1, -1), -1,
				Array(d.waypoints_px(repo)), d.carry_days)   # ride + march
		lines.append({"code": code, "order": d.order, "dest_px": dest, "days": days,
			"gold": gold, "refusal": refusal, "supply_town": d.supply_town,
			"hold_facing": d.hold.facing if d.hold != null else -1})
	return {"lines": lines, "total": total}


## Seal and send: every draft the review passes runs as its real order through
## `actions`, in code order — a courier and a fee each; one the review refuses, or whose
## order is refused on the live state, stays a draft with its reason. A draft is struck
## BEFORE its order runs, so ActionSystem's set-aside note never fires for its own
## deploy. {sent: [codes], refused: {code: why}}; each why, and the draft's `refused`,
## is a Msg (Msg.ok() while it may run).
static func deploy(repo: DataRepository, state: GameState, actions: ActionSystem) -> Dictionary:
	var sent: Array = []
	var refused: Dictionary = {}
	for line: Dictionary in review(repo, state, actions)["lines"]:
		var code := String(line["code"])
		var d := of(state, code)
		var why: Dictionary = line["refusal"]
		if Msg.is_ok(why):
			state.war_drafts.erase(code)
			for r: ActionRequest in d.orders(repo, state, code):
				why = actions.validate(r, state)
				if not Msg.is_ok(why):
					break
				actions.execute(r, state)
			if Msg.is_ok(why):
				sent.append(code)
				continue
		state.war_drafts[code] = d
		WarDraft.edit_of(state, code).refuse(why)
		refused[code] = why
	return {"sent": sent, "refused": refused}

