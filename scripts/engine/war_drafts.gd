class_name WarDrafts
extends RefCounted
## The WAR ROOM's drafts (owner 2026-10-02, spec 2026-10-02-war-room-v2 §3.1):
## an order pencilled on the table — no fee, no courier — until the council's
## resolutions are sealed (WarDrafts.deploy). One per regiment, the newest
## replacing the last, in whole metres; saved (GameState.war_drafts). A real
## order given the regiment elsewhere sets its draft aside (ActionSystem).

const MARCH := "march"
const GARRISON := "garrison"


## A march draft may name `waypoints` (pack px, in order), the load it
## should carry, `carry` days (spec 2026-10-07-march-waypoints ruling 8; -1
## leaves the load alone), and the town to supply it from at `supply_rate`
## (spec 2026-10-08-war-room-draw-orders ruling 15; "" none).
## A front's draft (spec 2026-10-11-war-room-front-line-design §1) carries
## `hold` {stance, facing} — the stance taken where the march arrives (or at
## once for a halt), facing a whole degree — and `front`, the stroke's id.
static func plant(repo: DataRepository, state: GameState, code: String, order: String, target_px: Vector2,
		waypoints: Array = [], carry := -1, supply_town := "", supply_rate := 0,
		hold: Dictionary = {}, front := "") -> void:
	var m := ArmySystem.pack_to_metres(repo, target_px) if order == MARCH else Vector2i.ZERO
	var d := {"order": order, "dest_x_m": m.x, "dest_y_m": m.y,
		"tick": state.tick, "day": state.day, "refused": Msg.ok()}
	if not hold.is_empty():
		d["hold"] = {"stance": String(hold.get("stance", WarFront.HOLD_STANCE)), "facing": int(hold.get("facing", 0))}
	if front != "":
		d["front"] = front
	if order == MARCH and not waypoints.is_empty():
		var wm: Array = []
		for w: Vector2 in waypoints:
			wm.append(ArmySystem.pack_to_metres(repo, w))
		d["waypoints_m"] = MarchRoute.to_pairs(wm)
	if order == MARCH and carry >= 0:
		d["carry_days"] = carry
	if order == MARCH and supply_town != "":
		d["supply_town"] = supply_town
		d["supply_rate"] = supply_rate
	state.war_drafts[code] = d


## Puts drafts back (the room's undo): each code's draft, or none for {}.
static func restore(state: GameState, drafts: Dictionary) -> void:
	for code: String in drafts:
		var d: Dictionary = drafts[code]
		if d.is_empty():
			state.war_drafts.erase(code)
		else:
			state.war_drafts[code] = d.duplicate(true)


static func strike(state: GameState, code: String) -> bool:
	return state.war_drafts.erase(code)


static func any(state: GameState) -> bool:
	return not state.war_drafts.is_empty()


static func codes(state: GameState) -> Array:
	var out: Array = state.war_drafts.keys()
	out.sort()
	return out


static func of(state: GameState, code: String) -> Dictionary:
	return state.war_drafts.get(code, {})


static func dest_px(repo: DataRepository, draft: Dictionary) -> Vector2:
	return ArmySystem.metres_to_pack(repo, Vector2i(int(draft["dest_x_m"]), int(draft["dest_y_m"])))


## A draft's waypoints in pack px, in order.
static func waypoints_px(repo: DataRepository, draft: Dictionary) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2i in MarchRoute.from_pairs(draft.get("waypoints_m", [])):
		out.append(ArmySystem.metres_to_pack(repo, p))
	return out


## Every real order a draft stands for, in the order they run: the supply
## point (SUPPLY_POINT_SET, only for a town its line does not draw on
## already), the load (SUPPLY_CARRY_SET, only when it changes the
## regiment's), then the march — one courier carrying all of them to the
## regiment (owner 2026-10-10, CourierSystem.joinable).
static func requests_from(repo: DataRepository, state: GameState, code: String, draft: Dictionary) -> Array:
	var out: Array = []
	var town := String(draft.get("supply_town", ""))
	if String(draft.get("order", "")) == MARCH and town != "" \
			and String(SupplyLines.line(state, code).get("town", "")) != town:
		# the warrant rides with the march's courier to the column (owner 2026-10-10)
		out.append(ActionRequest.make("SUPPLY_POINT_SET", {"regiment": code, "town": town,
			"rate": int(draft.get("supply_rate", 1000)), "with_column": true}))
	if String(draft.get("order", "")) == MARCH and draft.has("carry_days") \
			and int(draft["carry_days"]) != ArmySystem.carry_of(repo, Units.record_or_start(repo, state, code)):
		out.append(ActionRequest.make("SUPPLY_CARRY_SET", {"regiment": code, "days": int(draft["carry_days"])}))
	out.append(request_from(repo, code, draft))
	# a front's hold rides the same courier, taken where the march arrives
	# (spec 2026-10-11-war-room-front-line-design §1); a halt's at once
	if draft.has("hold"):
		var hold: Dictionary = draft["hold"]
		var params := {"regiment": code, "stance": String(hold.get("stance", WarFront.HOLD_STANCE)),
			"facing": int(hold.get("facing", 0))}
		if String(draft.get("order", "")) == MARCH:
			params["on_arrival"] = true
		out.append(ActionRequest.make("ARMY_STANCE", params))
	return out


## The real order a draft stands for.
static func request_of(repo: DataRepository, state: GameState, code: String) -> ActionRequest:
	return request_from(repo, code, of(state, code))


## The same, from a draft held in hand (WarDrafts.deploy strikes it first).
static func request_from(repo: DataRepository, code: String, draft: Dictionary) -> ActionRequest:
	if String(draft.get("order", "")) == MARCH:
		var to := dest_px(repo, draft)
		var params := {"regiment": code, "x": to.x, "y": to.y}
		if draft.has("waypoints_m"):
			var pairs: Array = []
			for w: Vector2 in waypoints_px(repo, draft):
				pairs.append([w.x, w.y])
			params["waypoints"] = pairs
		return ActionRequest.make("ARMY_MARCH", params)
	return ActionRequest.make("ARMY_GARRISON", {"regiment": code})


## The resolutions as they would be sealed now (spec 2026-10-02-war-room-v2
## §3.3), in code order. Each line: {code, order, dest_px (a march's target,
## else (-1, -1)), days, gold, refusal (a Msg; Msg.ok() when it would run), supply_town
## (a burg code or ""), hold_facing (a front's facing in degrees, else -1)};
## plus the total. The gold is MEASURED, not summed from tables: the orders
## run on ONE quiet copy of the state, each line spending before the next is
## weighed, so the review and the seal agree on a paused clock; a line
## `actions` refuses (the chest included: the order and its courier) spends
## nothing. The live state is not touched. No words: the war room writes them.
static func review(repo: DataRepository, state: GameState, actions: ActionSystem) -> Dictionary:
	var lines: Array = []
	var total := 0
	var sim := StateTx.trial(state)   # a what-if: never committed
	for code: String in codes(state):
		var d := of(state, code)
		# a march draft may carry a new load: its order runs first (spec
		# 2026-10-07-march-waypoints ruling 8), the line its gold and the march's
		var reqs := requests_from(repo, state, code, d)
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
			dest = dest_px(repo, d)
			days = CourierSystem.arrival_days(repo, state, code, dest, Vector2(-1, -1), -1,
				Array(waypoints_px(repo, d)), int(d.get("carry_days", -1)))   # ride + march
		lines.append({"code": code, "order": String(d["order"]), "dest_px": dest, "days": days,
			"gold": gold, "refusal": refusal, "supply_town": String(d.get("supply_town", "")),
			"hold_facing": int((d["hold"] as Dictionary).get("facing", 0)) if d.has("hold") else -1})
	return {"lines": lines, "total": total}


## Seal and send (spec §3.3): every draft the review passes runs as its real
## order through `actions`, in code order — a courier and a fee each; one the
## review refuses, or whose order is refused on the live state, stays a draft
## with its reason. A draft is struck BEFORE its order runs, so ActionSystem's
## set-aside note never fires for its own deploy. {sent: [codes], refused: {code: why}};
## each why, and the draft's `refused`, is a Msg (Msg.ok() while it may run).
static func deploy(repo: DataRepository, state: GameState, actions: ActionSystem) -> Dictionary:
	var sent: Array = []
	var refused: Dictionary = {}
	for line: Dictionary in review(repo, state, actions)["lines"]:
		var code := String(line["code"])
		var d := of(state, code)
		var why: Dictionary = line["refusal"]
		if Msg.is_ok(why):
			state.war_drafts.erase(code)
			for r: ActionRequest in requests_from(repo, state, code, d):
				why = actions.validate(r, state)
				if not Msg.is_ok(why):
					break
				actions.execute(r, state)
			if Msg.is_ok(why):
				sent.append(code)
				continue
		d["refused"] = why
		state.war_drafts[code] = d
		refused[code] = why
	return {"sent": sent, "refused": refused}

