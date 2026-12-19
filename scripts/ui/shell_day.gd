class_name ShellDay
extends RefCounted
## The day as the player meets it: whether time may run, a finished day's news
## and letters, the month's close, a work's milestones, the matter waiting on
## the table, and the king's map kept up with the state. GameShell makes one
## (`day`); the flow asks it each frame (`time_may_run`, `on_day_ended`).

## The shell these stand in.
var host: GameShell
## The waiting event last named on the news bar ("tick|event_id"): once a month.
var __announced_event := ""
## The king's and his couriers' snapshot for the map, made again only when the
## state moved.
var __king_bridge := KingMapBridge.new()


func _init(shell: GameShell) -> void:
	host = shell


## The news bar names who waits with the event on the table, once a month
## while it waits.
func announce_waiting_matter() -> void:
	if host.session.kernel.state == null or host.session.kernel.state.pending_event.is_empty():
		return
	var key := "%d|%s" % [host.session.kernel.state.tick, String(host.session.kernel.state.pending_event.get("event_id", ""))]
	if key == __announced_event:
		return
	__announced_event = key
	var p := ConversationBeats.event_presenter(host.session.kernel.state, host.session.kernel.data)
	if p != "":
		host.session.publish_news(Words.say(host.session.kernel.data, host.session.kernel.state, "ui.shell.waits", {"name": host.session.kernel.state.characters[p].display_name}))


## The map of the current screen kept up with the state: the king's order menu
## bound once, the battles' and the king's snapshots handed on when they moved.
func refresh_king_map() -> void:
	if host.session.kernel.state == null or host.current_screen == null or not host.current_screen.has_method("map3d_view"):
		return
	var view: Map3DView = host.current_screen.map3d_view()
	if view == null: return
	if not view.has_meta("king_orders_bound"):
		var menu := load("res://scenes/panels/king_order_menu.tscn").instantiate() as KingOrderMenu
		host.current_screen.add_child(menu)
		menu.follow(view, host.current_screen.find_child("ArmyOrders", true, false) as ArmyOrderMenu,
			host.current_screen.find_child("SpyOrders", true, false) as SpyOrderMenu)
		view.set_meta("king_orders_bound", true)
	if int(view.get_meta("battle_snapshot_revision", -1)) != host.battles.view_revision:
		view.apply_battle_snapshot(BattlePresentation.map_snapshot(host.session.kernel.data, host.session.kernel.state, host.session.kernel.data.resolve_realm("player_realm")))
		view.set_meta("battle_snapshot_revision", host.battles.view_revision)
	var snapshot := __king_bridge.make(host.session.kernel.data, host.session.kernel.state, host.game_settings.dev_mode(), host.session.kernel.revision)
	if int(view.get_meta("king_snapshot_revision", -1)) != __king_bridge.revision:
		view.call("apply_snapshot", snapshot)
		view.set_meta("king_snapshot_revision", __king_bridge.revision)


## Time runs on the court or the conversation, on a running clock, with the
## pause menu shut and no spy's report open or waiting (a sealed one may still
## be flying to the tab): no time banks behind it, or the days it held back
## would all run the frame after its Seal (final review M6).
func time_may_run() -> bool:
	if not host.state in [GameShell.State.COURT, GameShell.State.CONVERSATION] or host.session.kernel.state == null or host.session.clock.speed <= 0:
		return false
	if host.pause_menu() != null and host.pause_menu().visible:
		return false
	return host.reports.none_waiting()


## One completed day, for the player: its news (dated the day that ended, not
## the one begun), its new letters, and on the month's end the report and the
## waiting matter.
func on_day_ended(out: Dictionary) -> void:
	var notices: Dictionary = out["day_start"]
	var before := works_progress(notices)
	var missives_before := int(notices["missive_id"])
	host.session.news_day = int(out["ended"])
	# The news bar: a work's progress at each milestone,
	# then the day's own lines.
	announce_milestones(before, works_progress())
	for line: String in DayNews.lines(host.session.kernel.data, host.session.kernel.state, out):
		host.session.publish_news(line)
	var new_ids: Array = []
	for id in range(int(out.get("missives_from", missives_before)) + 1, host.session.kernel.state.next_missive_id + 1):
		new_ids.append(id)
	host.reports.on_new_missives(new_ids)
	if bool(out["ticked"]):
		host.pending_report = host.session.kernel.current_report
		announce_month(host.pending_report)
		if not host.session.kernel.state.pending_event.is_empty():
			# The event WAITS on the table as its presenter's matter 
			#the screen stays, the
			# presenter's miniature is marked and the bubble rises under it;
			# a click on them brings it on. Time runs on — an unheard matter
			# never stops the clock (the same day: 玩家不点开的话，
			# 游戏照样继续); the kernel holds it, and any chapter beat behind
			# it, until it is heard.
			if host.current_screen != null and host.current_screen.has_method("council_handle"):
				var seal := host.current_screen.council_handle() as WaxSeal
				if seal != null:
					seal.nudge()
	host.session.news_day = -1


## The kernel stopped the day on an error: the news bar says so (the session holds
## the clock until the player restarts or loads).
func on_day_stopped(error: Variant) -> void:
	host.session.publish_news(CampaignMessages.day_stopped(host.session.kernel.data, host.session.kernel.state, error))


## Every work in progress's share done: "cell|building" -> 0..1.
func works_progress(snapshot: Dictionary = {}) -> Dictionary:
	var out: Dictionary = {}
	if host.session.kernel.state == null:
		return out
	var observed: GameState = host.session.kernel.state
	if not snapshot.is_empty():
		observed = GameState.new()
		observed.tick = int(snapshot["tick"])
		observed.day = int(snapshot["day"])
		observed.manor_works = snapshot["works"]
	for key: String in observed.manor_works:
		for w: Dictionary in observed.manor_works[key]:
			out["%s|%s" % [key, String(w["building"])]] = ManorBuildings.work_progress(observed, int(key), String(w["building"]))
	return out


## A headline for every work that crossed a milestone (screens/ui/balance.csv
## news_build_milestone_1 and _2, 30% and 70%) between two readings;
## completion has its own line.
func announce_milestones(before: Dictionary, now: Dictionary) -> void:
	var marks := [host.session.kernel.data.bal("news_build_milestone_1"), host.session.kernel.data.bal("news_build_milestone_2")]
	var keys: Array = now.keys()
	keys.sort()
	for key: String in keys:
		var was := float(before.get(key, 0.0))
		var is_now := float(now[key])
		for mark: float in marks:
			if was < mark and is_now >= mark and is_now < 1.0:
				var cell := int(key.get_slice("|", 0))
				var code := key.get_slice("|", 1)
				host.session.publish_news(Words.say(host.session.kernel.data, host.session.kernel.state, "ui.news.build_milestone",
					{"building": code, "manor": cell, "pct": roundi(mark * 100.0)}))


## The month's close as news: what the crown's treasury and the lord's purse
## took, and an event if one waits. (Other important news is a placeholder
## for now: this is where it will go.)
func announce_month(report: TickReport) -> void:
	if report == null:
		return
	var crown := 0.0
	var lord := 0.0
	for d in report.metric_deltas:
		match String(d["metric"]):
			"treasury":
				crown += float(d["delta"])
			"lord_gold":
				lord += float(d["delta"])
	host.session.publish_news(Words.say(host.session.kernel.data, host.session.kernel.state, "ui.shell.month_closes", {"crown_signed": roundi(crown), "lord_signed": roundi(lord)}))
	announce_waiting_matter()


## Tools only: keep the clock short of the month's end (tools/map3d/bench.gd
## runs the clock for real per-frame cost, but a completed month can roll a
## random event mid-bench, which stops the clock and swaps the screen to the
## council — freeing whatever the caller is timing). The kernel rolls the day back
## to 1 once it passes `day_ceiling` (session.hold_day_before_month_end — the
## state is the kernel's to write); the root forgets its own accumulated clock
## seconds with it.
func hold_clock_before_month_end(day_ceiling: int) -> void:
	# posted only when due: the benches ask every frame, and a debug build's step costs the write seal
	if host.session.kernel.state == null or host.session.kernel.state.day <= day_ceiling:
		return
	host.session.send(&"hold_day_before_month_end", [day_ceiling], func(rolled: bool) -> void:
		if rolled:
			host.session.clock.forget_banked())
