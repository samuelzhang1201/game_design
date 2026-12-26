class_name ShellDay
extends RefCounted
## The day as the player meets it: whether time may run, a finished day's news
## and letters, the month's close, a work's milestones, the matter waiting on
## the table, the main story's event that opens by itself, and the king's map kept up with the
## state. GameShell makes one (`day`); the flow asks it each frame (`bring_story`, `time_may_run`,
## `on_day_ended`).

## The shell these stand in.
var host: GameShell
## The waiting event last named on the news bar ("tick|event_id"): once a month.
var __announced_event := ""
## The king's and his couriers' snapshot for the map, made again only when the
## state moved.
var __king_bridge := KingMapBridge.new()
## Who holds the clock while an event of the main story waits (PlayClock.hold).
const STORY := "story_event"
## The speed the clock ran at as the story stopped it, 0 when it stood.
var __speed_before := 0
## What stands on the talk sheet and is heard to its end before the story's event opens: a debate
## or the narration that was open as it came, or the event whose answer brought it (the stage has
## that next one in its queue).
var __heard_out: ConversationBeats.Beat


func _init(shell: GameShell) -> void:
	host = shell


## The news bar names who waits with the ambient event on the table, once a month
## while it waits.
func announce_waiting_matter() -> void:
	if host.session.kernel.state == null or host.session.kernel.state.pending_event == null or __story_waits():
		return
	var key := "%d|%s" % [host.session.kernel.state.tick, PendingEvent.id_of(host.session.kernel.state.pending_event)]
	if key == __announced_event:
		return
	__announced_event = key
	var p := ConversationBeats.event_presenter(host.session.kernel.state, host.session.kernel.data)
	if p != "":
		host.session.publish_news(Msg.make("ui.shell.waits", {"character": p}))


## Each frame: an event of the main story that waits before the crown opens the talk by itself, as a
## click on its presenter would, as soon as nothing covers the screen, the player neither writes
## nor reads what he was just told, and what was open on the talk sheet is over. The clock is held until it is answered.
func bring_story() -> void:
	if host.session.kernel.state == null or host.reign_screen() == null or host.session.clock.settling:
		return   # a day still settling has its letters to bring first (on_day_ended)
	var stage := host.current_screen as ConversationScene
	var on_sheet := stage.current_beat() if stage != null else null
	if stage != null and stage.is_unanswered():
		__heard_out = on_sheet
	elif host.session.kernel.state.pending_event == null or (stage != null and stage.is_put_off()):
		__heard_out = null
	__hold_for_story()
	if not __story_waits() or host.is_covered():
		return
	if stage != null and (on_sheet == null or on_sheet == __heard_out):   # null: it is opening
		return
	if host.reign_screen().is_occupied():
		return
	__heard_out = on_sheet   # an open stage walks to the presenter first, over a frame or two
	host.bring_event()


func __story_waits() -> bool:
	return EventSystem.is_story(host.session.kernel.data, PendingEvent.id_of(host.session.kernel.state.pending_event))


## The clock held while the story's event waits, and let go as it was before.
func __hold_for_story() -> void:
	var clock := host.session.clock
	if __story_waits() == clock.is_holding(STORY):
		return
	if clock.is_holding(STORY):
		clock.release(STORY)
		clock.set_speed(__speed_before)
	else:
		__speed_before = clock.speed
		clock.hold(STORY)


## The map of the current screen kept up with the state: the king's order menu
## bound once, the battles' and the king's snapshots handed on when they moved.
func refresh_king_map() -> void:
	var screen := host.reign_screen()
	if host.session.kernel.state == null or screen == null:
		return
	var view := screen.map3d_view()
	if view == null: return
	if not view.has_meta("king_orders_bound"):
		var menu := load("res://scenes/panels/king_order_menu.tscn").instantiate() as KingOrderMenu
		screen.add_child(menu)
		menu.follow(view, screen.find_child("ArmyOrders", true, false) as ArmyOrderMenu,
			screen.find_child("SpyOrders", true, false) as SpyOrderMenu)
		view.set_meta("king_orders_bound", true)
	if int(view.get_meta("battle_snapshot_revision", -1)) != host.battles.view_revision:
		var battles := BattlePresentation.map_snapshot(host.session.kernel.data, host.session.kernel.state, host.session.kernel.data.resolve_realm("player_realm"))
		view.apply_battle_snapshot(battles)
		host.battles.show_fields(battles.fields)
		view.set_meta("battle_snapshot_revision", host.battles.view_revision)
	# A view that has none yet gets the king's at once; it stands meanwhile in the day before.
	if not view.has_meta("king_snapshot_revision"):
		__king_step()
	elif not host.session.clock.settling \
			and __king_bridge.is_stale(host.session.kernel.state, host.game_settings.dev_mode(), host.session.kernel.revision):
		FrameShare.soon(host.session.frame_share, __king_work)
	else:
		__show_king(view)


## The king's snapshot made again for a state that moved: a day's preview, several milliseconds.
var __king_work := FrameWork.new(FrameWork.For.DAY, __king_step)


func __king_step() -> bool:
	var screen := host.reign_screen()
	var view: Map3DView = screen.map3d_view() if screen != null else null
	if view == null or host.session.kernel.state == null:
		return true
	if view.context() != null:
		__king_bridge.sight = view.context().game.sight
	__king_bridge.make(host.session.kernel.data, host.session.kernel.state, host.game_settings.dev_mode(), host.session.kernel.revision)
	__show_king(view)
	return true


## The snapshot last made on `view`, when it is not that view's already.
func __show_king(view: Map3DView) -> void:
	if int(view.get_meta("king_snapshot_revision", -1)) != __king_bridge.revision:
		view.apply_snapshot(__king_bridge.snapshot())
		view.set_meta("king_snapshot_revision", __king_bridge.revision)


## Time runs on the court or the conversation, on a running clock, with the
## pause menu shut, no card of the chapter standing and no spy's report open or waiting (a sealed one may still
## be flying to the tab): no time banks behind it, or the days it held back
## would all run the frame after its Seal.
func time_may_run() -> bool:
	if not host.state in [GameShell.State.COURT, GameShell.State.CONVERSATION] or host.session.kernel.state == null or host.session.clock.speed <= 0:
		return false
	if host.pause_menu() != null and host.pause_menu().visible:
		return false
	if host.cards.stands():
		return false
	return host.reports.none_waiting()


## One completed day, for the player: its news (dated the day that ended, not
## the one begun), its new letters, and on the month's end the report and the
## waiting matter.
func on_day_ended(out: DayReply) -> void:
	var before := __progress_of(out.day_start.works, Calendar.absolute_day(out.day_start.tick, out.day_start.day))
	host.session.news_day = out.ended
	# The news bar: a work's progress at each milestone,
	# then the day's own lines.
	announce_milestones(before, works_progress())
	for said: Dictionary in DayNews.lines(host.session.kernel.data, host.session.kernel.state, out):
		host.session.publish_news(said)
	var new_ids: Array = []
	for id in range(out.missives_from + 1, host.session.kernel.state.next_missive_id + 1):
		new_ids.append(id)
	host.reports.on_new_missives(new_ids)
	if out.ticked:
		announce_month(host.session.kernel.current_report)
		__hold_for_story()   # before another day of the same frame can begin
		if host.session.kernel.state.pending_event != null and not __story_waits():
			# An ambient event waits on the table as its presenter's matter: the screen stays, the
			# presenter's miniature is marked and the bubble rises under it; a click on them brings
			# it on. Time runs on meanwhile.
			if host.reign_screen() != null:
				var seal := host.reign_screen().council_handle() as WaxSeal
				if seal != null:
					seal.nudge()
	host.session.news_day = -1


## The kernel stopped the day on an error: the news bar says so (the session holds
## the clock until the player restarts or loads).
func on_day_stopped(error: Variant) -> void:
	host.session.publish_news(CampaignMessages.day_stopped(error))


## Every work in progress's share done: "cell|building" -> 0..1.
func works_progress() -> Dictionary:
	var state := host.session.kernel.state
	return __progress_of(state.manor_works, state.absolute_day()) if state != null else {}


static func __progress_of(works: Array[ManorWork], today: int) -> Dictionary:
	var out: Dictionary = {}
	for work in works:
		out["%d|%s" % [work.cell, work.building]] = work.progress(today)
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
				host.session.publish_news(Msg.make("ui.news.build_milestone",
					{"building": code, "manor": cell, "pct": roundi(mark * 100.0)}))


## The month's close as news: what the month brought the crown's treasury and the
## lord's purse, without what the king's own orders moved, and an event if one waits. (This is where other important news of
## the month goes.)
func announce_month(report: TickReport) -> void:
	if report == null:
		return
	var crown := report.purses["treasury"].gained() if report.purses.has("treasury") else 0.0
	var lord := report.purses["lord_gold"].gained() if report.purses.has("lord_gold") else 0.0
	host.session.publish_news(Msg.make("ui.shell.month_closes", {"crown_signed": roundi(crown), "lord_signed": roundi(lord)}))
	announce_waiting_matter()


## Tools only: keep the clock short of the month's end (tools/map3d/bench.gd
## runs the clock for real per-frame cost, but a completed month can roll a
## random event mid-bench, which stops the clock and swaps the screen to the
## council — freeing whatever the caller is timing). The kernel rolls the day back
## to 1 once it passes `day_ceiling` (its command hold_day_before_month_end — the
## state is the kernel's to write); the clock forgets its banked time
## with it.
func hold_clock_before_month_end(day_ceiling: int) -> void:
	# posted only when due: the benches ask every frame, and a debug build's step costs the write seal
	if host.session.kernel.state == null or host.session.kernel.state.day <= day_ceiling:
		return
	host.session.send(&"hold_day_before_month_end", [day_ceiling], func(rolled: bool) -> void:
		if rolled:
			host.session.clock.forget_banked())
