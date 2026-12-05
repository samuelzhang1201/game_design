extends Node
## Autoload "Game": the KERNEL. The one object that holds the running
## campaign (data, state, engine) and the one door through which anything
## outside scripts/engine/ changes it. Its public functions ARE the interface;
## everything named with a leading double underscore is the kernel's own.
## It decides no presentation: no player wording, no panel policy. Results
## are codes (Result) and raw engine dictionaries; scripts/ui/ turns them
## into words (CampaignMessages) and panels. Notifications go through SignalHub.
##
## Signals: every public function that writes the state says so ONCE, when
## it is done: plans writes with plans_changed, a letter read or seen with
## missive_read / missives_seen, every other write with state_changed (a
## typed order twice at most: once for the words heard, once when the
## model's answer has been applied). restart says battle_decision_changed
## only: there is no state left to read.
##
## Interface, by section:
##   Campaign   start_campaign, load_campaign, save_campaign, restart
##   Clock      clock_speed, resume_speed, clock_held, day_progress,
##              set_clock_speed, set_resume_speed, set_day_progress,
##              hold_clock, release_clock_holds, is_holding_clock
##   Day        advance_day, next_tick, pending_decision,
##              resolve_battle_decision, apply_event_choice, battle_view
##   Orders     try_execute, form_army_group, disband_army_group, the war
##              room's drafts and plans, move_to, missives, submit_free_text

var data: DataRepository
var state: GameState
var engine: TickEngine
var current_report: TickReport
var client: OpenAIClient
var voicer: Voicer
## Makes a new campaign from (data, seed): CampaignFactory.new_campaign unless
## the test suite hands its cached copier here (tests/pre_run.gd, tests/suite_data.gd).
var campaign_maker: Callable = CampaignFactory.new_campaign
## Where the pause menu's Save / Load Game keep the campaign. The suite's
## pre-run hook points it into its own directory, so a test pressing Save
## never overwrites the player's save or another running suite's file.
var save_path := "user://save.json"

func _ready() -> void:
	if OS.get_environment("CC_FORCE_OFFLINE") != "1":
		UserDirMigration.copy_missing(UserDirMigration.legacy_dir(), OS.get_user_data_dir(),
			PackedStringArray(["save.json", "config.json", "settings.cfg"]))
	data = DataRepository.load_all("res://data")
	assert(data != null, "data load failed: " + DataRepository.last_error)


# --- Campaign ---------------------------------------------------------------

## What start_campaign / load_campaign return. OK is 0, so test the result
## with `== Game.Result.OK`, never as a bool.
enum Result { OK = 0, NO_SAVE = -1, MAP_MISSING = -2, PERSONNEL = -3, ORGANIZATION = -4,
	OUTDATED = -5, CAMPAIGN_INVALID = -6 }

## The engine's own reason behind the last non-OK Result ("" after an OK):
## data for CampaignMessages, not player wording.
var last_error_detail: String:
	get: return __last_error_detail
var __last_error_detail := ""

## A new reign from `seed_value`. OK, or CAMPAIGN_INVALID with last_error_detail.
func start_campaign(seed_value: int = 42) -> Result:
	var candidate: GameState = campaign_maker.call(data, seed_value)
	if candidate == null:
		__last_error_detail = CampaignFactory.last_error
		return Result.CAMPAIGN_INVALID
	__begin_reign(candidate)
	SignalHub.state_changed.emit()
	return Result.OK


## Every way a reign begins or ends goes through here, so a new campaign, a
## loaded one and a restart (`reign` null) start from the same clean kernel:
## the clock stopped and unheld, the day's share at 0, no report, no news
## date, no prompts spent, a fresh LLM seam. The caller has validated `reign`.
func __begin_reign(reign: GameState) -> void:
	__reset_llm()
	state = reign
	engine = TickEngine.new(data) if reign != null else null
	current_report = null
	__last_error_detail = ""
	__prompts_this_tick = 0
	__news_day = -1
	__day_progress = 0.0
	set_clock_speed(0)
	release_clock_holds("", true)  # a reign never inherits the previous one's holds


# --- Clock ------------------------------------------------------------------

## The clock (owner 2026-09-13): 0 is paused, 1 a day per time_day_seconds,
## 2 and 4 that many times faster. Only GameRoot's _process reads it, on
## the court; the simulation never sees a second.
var clock_speed: int:
	get: return __clock_speed
var __clock_speed: int = 0
## The speed a stopped clock resumes at (the Space bar, ClockControls.toggle):
## the last one that ran, 1 before any. Kept with a day the save interrupted.
var resume_speed: int:
	get: return __resume_speed
var __resume_speed := 1
## The share of the current day already gone, 0..1 — GameRoot's clock writes
## it, the 3D map's sun reads it (owner 2026-09-27: the light turns with the day).
## Presentation only: the simulation never sees it.
var day_progress: float:
	get: return __day_progress
var __day_progress := 0.0
## Who holds the clock still ("ledger", "war_room", "recruitment",
## "battle_decision", "simulation_error"): while anyone does, nothing starts it.
var __clock_holders: Dictionary = {}
## Whether anyone holds the clock still.
var clock_held: bool:
	get: return not __clock_holders.is_empty()

## Sets the clock's speed. False when refused: a speed not in the table, or a
## start while the clock is held (owner 2026-10-01: nothing starts a held clock).
func set_clock_speed(speed: int) -> bool:
	var allowed := [0, 1, int(data.bal("time_speed_fast")), int(data.bal("time_speed_faster"))]
	if not speed in allowed:
		return false
	if speed > 0 and clock_held:
		return false
	if speed > 0:
		__resume_speed = speed
	if __clock_speed == speed:
		return true
	__clock_speed = speed
	SignalHub.clock_changed.emit(speed)
	return true

## The speed a stopped clock resumes at; a load restores the saved one.
func set_resume_speed(speed: int) -> void:
	if speed in [1, int(data.bal("time_speed_fast")), int(data.bal("time_speed_faster"))]:
		__resume_speed = speed

func set_day_progress(share: float) -> void:
	__day_progress = clampf(share, 0.0, 1.0)

## Holds the clock still (stopping it) on behalf of `who`. Letting go starts
## nothing; the player does (owner 2026-10-01).
func hold_clock(who: String) -> void:
	set_clock_speed(0)
	__clock_holders[who] = true
	__emit_held()

## Lets go of `who`'s hold. False when refused: "battle_decision" stays held
## while a decision is pending. `force` lets go of every hold (a new reign, a
## restart) except a pending decision's.
func release_clock_holds(who: String, force := false) -> bool:
	var deciding := not pending_decision().is_empty()
	if force:
		__clock_holders.clear()
		if deciding:
			__clock_holders["battle_decision"] = true
			set_clock_speed(0)
		__emit_held()
		return true
	if who == "battle_decision" and deciding:
		return false
	__clock_holders.erase(who)
	__emit_held()
	return true

## Whether `who` holds the clock now.
func is_holding_clock(who: String) -> bool:
	return __clock_holders.has(who)

var __held_said := false

func __emit_held() -> void:
	if __held_said == clock_held:
		return
	__held_said = clock_held
	SignalHub.clock_held_changed.emit(clock_held)


## Tools only (tools/map3d/bench.gd, through GameRoot): roll the day back
## to 1 once it passes `day_ceiling`, so a timed run never reaches the
## month's end — a completed month can roll a random event, which stops the
## clock and swaps the screen mid-measurement. Returns whether it rolled
## back. Lives here, not on GameRoot, because only Game writes the state
## (final review, owner 2026-09-18).
func hold_day_before_month_end(day_ceiling: int) -> bool:
	if state == null or state.day <= day_ceiling:
		return false
	state.day = 1
	SignalHub.state_changed.emit()
	return true


# --- Day --------------------------------------------------------------------

## One day of the clock (owner 2026-09-13). Works step; when the day is the
## tick's last, the tick itself runs and its report goes out. Returns
## {status, ticked, finished: [{cell, building}], arrived, couriers, supply
## (the supply lines' events, TickEngine.day_supply), raids} and, on the
## tick, idled: the buildings newly idle for want of inputs (M5). A day that
## stops short returns its status, error and the raw pending `decision`.
func advance_day() -> Dictionary:
	var ended := state.absolute_day()
	var notices: Dictionary = state.day_resolution.get("ui_day_start", {})
	if notices.is_empty():
		notices = {"tick": state.tick, "day": state.day, "missive_id": state.next_missive_id,
			"works": state.manor_works.duplicate(true)}
	var supported := state.day_resolution.is_empty() or DayResolution.incompatibility_reason(state.day_resolution) == ""
	var result := engine.resolve_day(state)
	if result["status"] != "complete":
		if supported:
			state.day_resolution["ui_day_start"] = notices
			state.day_resolution["ui_resume_speed"] = __resume_speed
		__day_progress = 0.0
		if result["status"] == "error":
			hold_clock("simulation_error")
			publish_news("The day's resolution stopped: " + String(result["error"]))
		__sync_battle_decision()
		SignalHub.state_changed.emit()
		return {"status": result["status"], "error": result.get("error", ""),
			"decision": pending_decision(), "ticked": false, "ended": ended,
			"finished": [], "arrived": [], "couriers": [], "supply": [], "raids": []}
	if bool(result["ticked"]):
		__publish_tick(result["report"])
	SignalHub.state_changed.emit()
	var journal: Dictionary = result["journal"]
	return {"status": "complete", "ticked": result["ticked"], "finished": journal["works"],
		"arrived": journal["arrivals"], "couriers": journal["couriers"], "ended": result["ended"],
		"missives_from": notices["missive_id"], "ui_day_start": notices,
		"supply": journal["supply"], "raids": journal["raids"],
		"idled": engine.newly_idle if result["ticked"] else [],
		"hazards": engine.month_hazard_news if result["ticked"] else []}

func next_tick() -> TickReport:
	var report := engine.advance(state)
	if report == null:
		__sync_battle_decision()
		SignalHub.state_changed.emit()
		return null
	__publish_tick(report)
	SignalHub.state_changed.emit()
	return report

func __publish_tick(report: TickReport) -> void:
	__prompts_this_tick = 0
	current_report = report
	SignalHub.report_ready.emit(current_report)

## The battle decision the day waits on, as the engine holds it
## ({token, kind, battle_id, ...}), or {} when none is open. The panels show
## it through BattlePresentation.decision.
func pending_decision() -> Dictionary:
	if state == null:
		return {}
	var pending: Dictionary = state.day_resolution.get("pending_decision", {})
	if pending.is_empty() or String(pending.get("selected", "")) != "":
		return {}
	return pending

func resolve_battle_decision(token: String, choice: String) -> Dictionary:
	if state == null or engine == null:
		return {"status": "stale"}
	var pending: Dictionary = state.day_resolution.get("pending_decision", {})
	var encounter := String(pending.get("kind", "")) == "encounter"
	var result := engine.resolve_decision(state, token, choice)
	if result["status"] == "accepted":
		set_clock_speed(0)
		__day_progress = 0.0
		__sync_battle_decision()
		# Owner 2026-12-03 (对峙界面照常弹出，点击后不要暂停游戏): the face-off's
		# notice stops the clock while it is up; its "continue" runs it on at the
		# remembered speed. A battle event's choice still leaves it paused.
		if encounter:
			set_clock_speed(__resume_speed)
		SignalHub.state_changed.emit()
	return result

## A pending decision holds the clock; none lets go. The signals carry the
## raw pending decision ({} when none).
func __sync_battle_decision() -> void:
	var pending := pending_decision()
	if pending.is_empty():
		release_clock_holds("battle_decision")
	else:
		hold_clock("battle_decision")
	SignalHub.battle_decision_changed.emit(pending)
	if not pending.is_empty():
		SignalHub.battle_decision_requested.emit(pending)

func battle_view() -> Dictionary:
	return BattlePresentation.snapshot(data, state, data.resolve_realm("player_realm"))

func apply_event_choice(choice_id: String) -> Dictionary:
	var out := engine.events.apply_choice(choice_id, state)
	if not out.is_empty():
		SignalHub.state_changed.emit()
	return out

func try_execute(req: ActionRequest) -> Dictionary:
	var out := __execute(req)
	if bool(out["ok"]):
		SignalHub.state_changed.emit()
	return out

## One order validated and run, saying nothing: the callers say it once.
func __execute(req: ActionRequest) -> Dictionary:
	var err := engine.actions.validate(req, state)
	if err != "":
		return {"ok": false, "error": err, "outcome": null}
	return {"ok": true, "error": "", "outcome": engine.actions.execute(req, state)}


## Armies as selection groups (spec 2026-11-27-army-groups-design): the crown's
## bookkeeping of which regiments it commands together — not an order (no cost,
## no courier). Game is their only writer. {ok, id} or {ok: false, error}.
func form_army_group(codes: Array) -> Dictionary:
	var out := ArmyGroups.form(data, state, codes, "formed by the crown")
	if bool(out["ok"]):
		SignalHub.state_changed.emit()
	return out


func disband_army_group(id: String) -> void:
	if ArmyGroups.disband(data, state, id, "disbanded by the crown"):
		SignalHub.state_changed.emit()


## The WAR ROOM's drafts (spec 2026-10-02-war-room-v2 §3): pencilled, not
## sent. Game is their only writer.
func plant_draft(code: String, order: String, dest_px: Vector2, waypoints: Array = [], carry := -1,
		supply_town := "", supply_rate := 0, hold: Dictionary = {}, front := "") -> void:
	WarDrafts.plant(data, state, code, order, dest_px, waypoints, carry, supply_town, supply_rate, hold, front)
	SignalHub.state_changed.emit()


## A blue front drawn for `codes` (spec 2026-10-11-war-room-front-line-design
## §1): each regiment's post along the stroke `stroke_id` (WarFront.assign, by
## its place along the line) becomes its draft — a march to the post holding
## `hold` facing the teeth on arrival, or a halt with the hold where it
## already stands (within 1 pack px). {planted: [codes], refused: {code: why}}.
func plant_front(stroke_id: String, codes: Array) -> Dictionary:
	var out := {"planted": [], "refused": {}}
	if state == null:
		return out
	var stroke: Dictionary = state.war_plans[WarPlans.STROKES].get(stroke_id, {})
	if stroke.is_empty():
		return out
	var positions := {}
	for c: Variant in codes:
		var reg := Units.row(data, String(c), state)
		positions[String(c)] = Vector2(ArmySystem.pack_to_metres(data, ArmySystem.position_of(data, state, reg)))
	for a: Dictionary in WarFront.assign(data, stroke, codes, positions):
		var code := String(a["code"])
		var px := ArmySystem.metres_to_pack(data, a["dest_m"])
		var hold := {"stance": WarFront.HOLD_STANCE, "facing": int(a["facing_deg"])}
		var here := ArmySystem.position_of(data, state, Units.row(data, code, state))
		if here.distance_to(px) <= 1.0:
			WarDrafts.plant(data, state, code, WarDrafts.GARRISON, px, [], -1, "", 0, hold, stroke_id)
			out["planted"].append(code)
			continue
		var why := engine.actions.validate_place(ActionRequest.make("ARMY_MARCH", {"regiment": code, "x": px.x, "y": px.y}), state)
		if why != "":
			out["refused"][code] = why
			continue
		WarDrafts.plant(data, state, code, WarDrafts.MARCH, px, [], -1, "", 0, hold, stroke_id)
		out["planted"].append(code)
	if not out["planted"].is_empty():
		SignalHub.state_changed.emit()
	return out


func restore_drafts(drafts: Dictionary) -> void:
	WarDrafts.restore(state, drafts)
	SignalHub.state_changed.emit()


func strike_draft(code: String) -> void:
	if WarDrafts.strike(state, code):
		SignalHub.state_changed.emit()


func discard_drafts() -> void:
	if WarDrafts.any(state):
		state.war_drafts.clear()
		SignalHub.state_changed.emit()


## The WAR ROOM's plans (spec 2026-10-07-war-room-annotations-and-planning-
## pieces): the player's own paper. Game is their only writer; each write that
## lands says plans_changed.
func __plans(done: Variant) -> Variant:
	if landed(done):
		SignalHub.plans_changed.emit()
	return done


## Whether a plans write landed: true, a new id, or a count above 0.
static func landed(done: Variant) -> bool:
	return (done is bool and done) or (done is String and done != "") or (done is int and done > 0)


func place_plan_piece(arm: String, heads: int, side: String, at: Vector2, facing_deg: int) -> String:
	return __plans(WarPlans.place(data, state, arm, heads, side, at, facing_deg))


func move_plan_piece(id: String, to: Vector2, facing_deg: int) -> bool:
	return __plans(WarPlans.move_piece(data, state, id, to, facing_deg))


func edit_plan_piece(id: String, arm: String, heads: int, side: String) -> bool:
	return __plans(WarPlans.edit_piece(data, state, id, arm, heads, side))


func remove_plan(id: String) -> bool:
	return __plans(WarPlans.remove(state, id))


func clear_plans(kind: String, rect: Rect2) -> int:
	return __plans(WarPlans.clear(data, state, kind, rect))


func draw_plan(kind: String, colour: String, pts: PackedVector2Array, r_px: float, plan_name: String, dashed: bool,
		flip := -1, of := "") -> String:
	return __plans(WarPlans.draw(data, state, kind, colour, pts, r_px, plan_name, dashed, flip, of))


func reshape_plan(id: String, pts: PackedVector2Array, r_px := -1.0) -> bool:
	return __plans(WarPlans.reshape(data, state, id, pts, r_px))


func shift_plan(id: String, offset: Vector2) -> bool:
	return __plans(WarPlans.shift(data, state, id, offset))


func restyle_plan(id: String, changes: Dictionary) -> bool:
	return __plans(WarPlans.restyle(data, state, id, changes))


## The room's undo: a snapshot of war_plans put back.
func restore_plans(snapshot: Dictionary) -> void:
	WarPlans.restore(state, snapshot)
	SignalHub.plans_changed.emit()


## The resolutions as they would be sealed now (spec §3.3): each draft's
## line — who, the order, where to, days, its gold — and why it would be
## refused. The gold is MEASURED, not summed from tables: the orders run in
## code order on ONE quiet copy of the state (the order's own cost, its
## always-rows and its courier's fee, whatever they are), each line spending
## before the next is weighed, so the review and the seal agree on a paused
## clock; a line validate refuses (the chest included: _validate_army counts
## the order and its courier) spends nothing.
func review_drafts() -> Dictionary:
	var lines: Array = []
	var total := 0
	var sim := GameState.from_dict(state.to_dict(), false)
	for code: String in WarDrafts.codes(state):
		var d := WarDrafts.of(state, code)
		# a march draft may carry a new load: its order runs first (spec
		# 2026-10-07-march-waypoints ruling 8), the line its gold and the march's
		var reqs := WarDrafts.requests_from(data, state, code, d)
		var req: ActionRequest = reqs.back()
		for r: ActionRequest in reqs:   # the march, when a front's stance rides behind it
			if r.action_code == "ARMY_MARCH":
				req = r
		var reg := Units.row(data, code, state)
		# each order weighed after the one before it has spent; a draft of two
		# runs on its own copy, kept only when both pass (nothing half-spent)
		var trial := sim if reqs.size() == 1 else GameState.from_dict(sim.to_dict(), false)
		var chest := float(trial.metrics.get("treasury", 0.0))
		var refusal := ""
		trial.war_drafts.erase(code)
		for r: ActionRequest in reqs:
			refusal = engine.actions.validate(r, trial)
			if refusal != "":
				break
			engine.actions.execute(r, trial)
		var gold := 0
		if refusal == "":
			sim = trial
			gold = int(round(chest - float(sim.metrics.get("treasury", 0.0))))
			total += gold
		var to := "where it stands"
		var days := 0
		if req.action_code == "ARMY_MARCH":
			var dest := WarDrafts.dest_px(data, d)
			to = Intel.place_label(data, state, dest)
			days = CourierSystem.arrival_days(data, state, code, dest, Vector2(-1, -1), -1,
				Array(WarDrafts.waypoints_px(data, d)), int(d.get("carry_days", -1)))   # ride + march
		var town := String(d.get("supply_town", ""))
		lines.append({"code": code, "label": String(reg.get("label", code)), "order": String(d["order"]),
			"to": to, "days": days, "gold": gold, "refusal": refusal,
			"supply": String((data.burgs.get(town, {}) as Dictionary).get("label", town)) if town != "" else "",
			"hold": WarFront.compass_words(int((d["hold"] as Dictionary).get("facing", 0))) if d.has("hold") else ""})
	return {"lines": lines, "total": total}


## Seal and send (spec §3.3): every draft the review passes runs through
## try_execute as its real order, in code order — a courier and a fee each;
## one the review refuses stays a draft with its reason. A draft is struck
## BEFORE its order runs, so ActionSystem's set-aside note never fires for its
## own deploy.
func deploy_drafts() -> Dictionary:
	var sent: Array = []
	var refused: Dictionary = {}
	for line: Dictionary in review_drafts()["lines"]:
		var code := String(line["code"])
		var d := WarDrafts.of(state, code)
		var why := String(line["refusal"])
		if why == "":
			state.war_drafts.erase(code)
			var out := {}
			for r: ActionRequest in WarDrafts.requests_from(data, state, code, d):
				out = __execute(r)
				if not bool(out.get("ok", false)):
					break
			if bool(out.get("ok", false)):
				sent.append(code)
				continue
			why = String(out.get("error", ""))
		d["refused"] = why
		state.war_drafts[code] = d
		refused[code] = why
	SignalHub.state_changed.emit()
	return {"sent": sent, "refused": refused}

## Free movement within the current region (user ruling 2026-08-30: no time
## cost). Returns false (and moves nothing) for an unknown or out-of-region
## location. No tick advances.
func move_to(location_code: String) -> bool:
	if state == null or not LocationSystem.can_move(data, state, location_code):
		return false
	state.current_location = location_code
	SignalHub.state_changed.emit()
	return true

## Routes one headline to whatever is showing news (currently the bottom
## ticker). Presentation-only: no sim state is touched.
## The absolute day a headline published now is dated (NewsTicker): the day
## that just ENDED while GameRoot tells of its end (news_dated_to), else the
## day now running (owner 2026-10-06: 顶栏日期滞后一天).
var __news_day := -1

func news_dated_to(abs_day: int) -> void:
	__news_day = abs_day

func news_day() -> int:
	if __news_day > 0:
		return __news_day
	return state.absolute_day() if state != null else 0

func publish_news(text: String) -> void:
	if text.strip_edges() == "":
		return
	SignalHub.news_published.emit(text)

## Mark a letter read (the Missive board's select): state changes go
## through Game, never a screen writing Game.state itself.
func mark_missive_read(id: int) -> void:
	if state == null:
		return
	MissiveLog.mark_read(state, id)
	SignalHub.missive_read.emit(id)

## Mark letters SEEN (owner 2026-10-10): all of them when a Missive board is
## shown (or open as more land), one when a spy's report opens in its dialog.
func mark_missives_seen(id := -1) -> void:
	if state == null:
		return
	if MissiveLog.mark_seen(state, id):
		SignalHub.missives_seen.emit()

## Writes the campaign to `path` (Game.save_path for the player's own save).
func save_campaign(path: String) -> bool:
	return SaveLoad.save_game(state, path)

## Reads the campaign at `path` and makes it the running one. OK, or the
## Result that stopped it (last_error_detail says the engine's reason); a
## refused load leaves the running campaign and the map pack as they were.
func load_campaign(path: String) -> Result:
	var loaded := SaveLoad.load_game(path)
	if loaded == null:
		__last_error_detail = SaveLoad.last_error
		return Result.OUTDATED if SaveLoad.last_error == "outdated" else Result.NO_SAVE
	# The save names its world. Swap the pack in before the state goes live,
	# and refuse rather than silently drop the player into a different map
	# than the one they saved in. Pre-map_id saves ("") keep the default.
	var previous_map := data.map_id
	if loaded.map_id != "" and loaded.map_id != data.map_id:
		if not data.load_map(loaded.map_id):
			push_error("load_campaign: save needs map '%s' which is not installed"
				% loaded.map_id)
			__last_error_detail = loaded.map_id
			return Result.MAP_MISSING
	var personnel := MilitaryBootstrap.migrate(data, loaded)
	if personnel.has("error"):
		if data.map_id != previous_map:
			data.load_map(previous_map)
		__last_error_detail = String(personnel["error"])
		return Result.PERSONNEL
	var organization := MilitaryReorganization.reconcile(data, loaded)
	if organization.get("status", "error") == "error":
		if data.map_id != previous_map:
			data.load_map(previous_map)
		__last_error_detail = String(organization.get("error", "invalid organization"))
		return Result.ORGANIZATION
	KingSystem.ensure(data, loaded)
	__begin_reign(loaded)
	# A loaded reign opens stopped; the speed its interrupted day kept is the
	# one Space resumes at.
	set_resume_speed(int(state.day_resolution.get("ui_resume_speed", __resume_speed)))
	# Older saves: what each system added since is computed once from the
	# state that loaded.
	Intel.ensure_wealth_tiers(data, state)  # the wealth tiers (Ruling 15)
	ArmySystem.ensure(data, state)  # a save from before the carried load: its load and cap now
	EnemyAi.ensure_deployments(data, state)  # restore actual siege deployment without replaying the day
	TownStores.ensure(data, state)  # a save from before the town stores
	Hazards.ensure(data, state)
	LawSystem.ensure(data, state)  # a save from before the laws
	DevelopmentSystem.ensure(data, state)  # a save from before the development axes
	__sync_battle_decision()
	SignalHub.state_changed.emit()
	return Result.OK

## Restart flow (R12): return to MENU with a clean sim + LLM seam. Called by
## GameRoot's global R handler.
func restart() -> void:
	__begin_reign(null)
	SignalHub.battle_decision_changed.emit({})

func __ensure_llm() -> void:
	if voicer != null:
		return
	client = OpenAIClient.new()
	add_child(client)
	voicer = Voicer.new(client)
	add_child(voicer)

## Tears down any LLM seam (real OpenAIClient, or a test-injected fake — see
## use_client_for_tests) left over from a previous campaign, so a new
## campaign starts with a clean __ensure_llm(). Without this, Game (an
## autoload, so its state outlives any one test) could hold a Voicer wrapping
## a client Node a *previous* test already freed (e.g. via
## add_child_autofree), and the next call that touches the LLM seam
## (submit_free_text, an order) would connect a signal on a freed
## object.
func __reset_llm() -> void:
	if voicer != null:
		voicer.queue_free()
		voicer = null
	if client != null:
		client.queue_free()
		client = null

## Voices a pending event's scene through the Voicer (see Voicer.voice_event).
## UI callers should route through here rather than calling TemplateVoicer
## directly, so a configured key is actually used for mini/flagship events.
func voice_event_scene(ev: Dictionary, cb: Callable) -> void:
	__ensure_llm()
	voicer.voice_event(ev, state, data, cb)

## Test-only seam: swap in a fake client (same signal/method surface as
## OpenAIClient) so tests exercise Voicer's real parsing/validation path
## without a network call. See tests/ui/test_court_screen.gd.
func use_client_for_tests(fake: Node) -> void:
	if voicer != null:
		voicer.queue_free()
	if client != null:
		client.queue_free()
		client = null
	voicer = Voicer.new(fake)
	add_child(voicer)

## Game is an autoload, so it is never freed mid-run — but GUT can tear down
## the SceneTree between full test-suite runs, and any leftover client/voicer
## Nodes must go with it or GUT's ObjectDB leak check at exit fires. Mirrors
## __reset_llm's teardown.
func _exit_tree() -> void:
	if voicer != null:
		voicer.queue_free()
	if client != null:
		client.queue_free()

## LLM parse calls per tick are capped (balance: prompt_calls_per_tick) so a
## player cannot burn unbounded API spend; over-cap orders are refused
## in-fiction without any API call. Clicked buttons remain free and unlimited.
var __prompts_this_tick := 0

## `speaker_hint`: the character the player is literally facing (the
## conversation stage passes its current beat's minister) — used to pick who
## answers conversational text; the court screen passes none and the
## Chancellor, "your primary voice" (council_seats.csv), answers instead.
## `audience`: everyone the words reach — the conversation screen's explicit
## selection, or the whole room when nothing is selected. All of them
## remember hearing it (AgentMemory); exactly one of them answers, so cost
## stays at one call per utterance however many people are listening.
## Empty audience falls back to whoever is at the player's location.
func submit_free_text(text: String, cb: Callable, speaker_hint: String = "",
		audience: Array = []) -> void:
	if __prompts_this_tick >= int(data.bal("prompt_calls_per_tick")):
		cb.call({"ok": false, "executed": [], "rejected": [],
			"error": "the council will hear no more orders this month"})
		return
	__prompts_this_tick += 1
	var heard_by: Array = audience if not audience.is_empty() \
		else LocationSystem.occupants(data, state, state.current_location)
	for id in heard_by:
		AgentMemory.remember(data, state, String(id), "you", text,
			heard_by, state.current_location, state.tick)
	if not heard_by.is_empty():
		SignalHub.state_changed.emit()
	__ensure_llm()
	# One call, two parts (spec 2026-09-09 §4): the engine picks who answers
	# BEFORE the call so the model speaks in one persona; the reply's
	# narrative is printed under that name and its impacts go through the
	# ledger, the actions through ActionSystem, both via OrderPipeline.
	var speaker := __order_speaker(text, speaker_hint, heard_by)
	voicer.order(text, speaker, current_report, state, data,
		func(res: Dictionary):
			if not res["ok"]:
				cb.call({"ok": false, "executed": [], "rejected": [], "error": res["error"]})
				return
			var out := OrderPipeline.apply_order(data, state, engine, res["actions"],
				res["world"], res["court_reaction"], "order")
			var result := {"ok": true, "executed": out["executed"], "rejected": out["rejected"],
				"error": "", "ledger": out["ledger"], "world_effects": out["world_effects"],
				"world_rejected": out["world_rejected"]}
			var narrative := String(res.get("narrative", ""))
			if __addressed_absent(res["court_reaction"], heard_by):
				# The player named someone who is NOT here (user ruling
				# 2026-08-30: no conversations with the absent): a herald note
				# replaces whatever voice the model used.
				result["reply"] = {"speaker": "Herald", "speaker_id": "", "degraded": true,
					"text": TemplateVoicer.line_for(data, "converse_no_one", [], state.tick)}
			elif narrative != "":
				var reply := {"speaker": __speaker_name(speaker), "speaker_id": speaker,
					"text": narrative, "degraded": false}
				__remember_reply(reply, heard_by)
				result["reply"] = reply
			SignalHub.state_changed.emit()
			cb.call(result))

## True when the reply addressed real characters and none of them heard it.
func __addressed_absent(court_reaction: Dictionary, heard_by: Array) -> bool:
	var named := 0
	for id in court_reaction.get("addressed", []):
		if state.characters.has(String(id)) and String(id) != "you":
			named += 1
			if String(id) in heard_by:
				return false
	return named > 0

## A conversational reply is itself words spoken aloud: everyone who heard
## the question heard the answer — the speaker included, so a character
## remembers what they themselves said (review finding 2026-09-01: memory
## recorded only the ruler's voice). Herald fallbacks (speaker_id "") are
## out-of-fiction notes and are not remembered.
func __remember_reply(reply: Dictionary, heard_by: Array) -> void:
	var sid := String(reply.get("speaker_id", ""))
	if sid == "" or not state.characters.has(sid):
		return
	for id in heard_by:
		AgentMemory.remember(data, state, String(id), sid,
			String(reply.get("text", "")), heard_by, state.current_location,
			state.tick)

func __speaker_name(id: String) -> String:
	return (state.characters[id] as Character).display_name if state.characters.has(id) else "Herald"

## Who answers, chosen BEFORE the call so the model speaks in one persona:
## the character the player faces; else someone present whose name or seat
## the text mentions; else the present holder of the seat whose topics the
## text touches; else the Chancellor if present; else anyone present; else ""
## for the herald. Only someone at the player's location may answer
## (user ruling 2026-08-30: no conversations with the absent).
func __order_speaker(text: String, hint: String, audience: Array) -> String:
	var present: Array = audience if not audience.is_empty() \
		else LocationSystem.occupants(data, state, state.current_location)
	if hint in present:
		return hint
	var lower := text.to_lower()
	for id in present:
		var c: Character = state.characters.get(String(id))
		if c == null or String(id) == "you":
			continue
		for token in c.display_name.split(" ", false):
			if token.length() > 3 and lower.contains(token.to_lower()):
				return String(id)
		if c.seat != "" and lower.contains(c.seat.to_lower()):
			return String(id)
	# A question in a seat's domain goes to that seat's holder when present
	# ("how is my army?" -> the Marshal): council_seats.csv `topics`.
	for seat: String in data.seats:
		var holder := String(state.council.get(seat, ""))
		if holder == "" or not holder in present:
			continue
		for word in String(data.seats[seat].get("topics", "")).split("|", false):
			if __mentions(lower, word):
				return holder
	var chancellor := String(state.council.get("chancellor", ""))
	if chancellor in present:
		return chancellor
	return String(present[0]) if not present.is_empty() else ""

## Whole-word match, so "port" does not fire on "important".
func __mentions(lower: String, word: String) -> bool:
	var at := lower.find(word)
	while at >= 0:
		var before_ok := at == 0 or not __is_word_char(lower.unicode_at(at - 1))
		var end := at + word.length()
		var after_ok := end >= lower.length() or not __is_word_char(lower.unicode_at(end))
		if before_ok and after_ok:
			return true
		at = lower.find(word, at + 1)
	return false

func __is_word_char(c: int) -> bool:
	return (c >= 97 and c <= 122) or (c >= 48 and c <= 57) or c == 95
