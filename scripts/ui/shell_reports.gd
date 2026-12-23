class_name ShellReports
extends RefCounted
## The letters waiting to open: a spy's report and the end of a battle the king
## attended stop the clock and open, one at a time in id order, the first in the
## shell's report dialog, the second as the battle's result; every other letter
## flies an envelope to the MISSIVE tab. GameShell
## makes one (`reports`) and reaches its dialog, tab and news bar through `host`.

## The shell whose dialog, tab and news bar these are.
var host: GameShell
## Letters waiting to open, oldest first.
var pending: Array = []


func _init(shell: GameShell) -> void:
	host = shell


## Asked again before each day of a frame: a spy's arrival (on_new_missives)
## can leave a report waiting mid-loop, and no further day runs once it does
## (two spies can land in one frame).
func none_waiting() -> bool:
	return pending.is_empty() and not __one_stands()


func __one_stands() -> bool:
	return host.report_popup().visible or host.battles.result_of_the_day_stands()


## The battle whose end letter `m` tells first-hand, the king having been there; -1 for any other
## letter. A courier's report of a battle is a letter like the rest: its result opens from it. So is
## the letter of a field left on the envoys' terms: nobody fought, and the parley window told the king.
static func __attended_end(m: Dictionary) -> int:
	var details: Dictionary = m.get("details", {})
	if String(m["kind"]) != "battle" or details.is_empty() \
			or String((details.get("outcome", {}) as Dictionary).get("why", "")) in BattleEnvoys.ENDS.values():
		return -1
	return int(m["battle_id"])


## The MISSIVE tab's own rect, for both the receipt and the seal flight.
func __tab_rect() -> Rect2:
	return host.bottom_bar().button("MISSIVE").get_global_rect()


## New letters from a day's step: a spy's report or an attended battle's end stops
## the clock and opens (one at a time, in id order); a receipt or a
## monthly report flies a small envelope from the news bar and interrupts
## nothing. Nothing here ever restarts the clock.
func on_new_missives(ids: Array) -> void:
	for id: int in ids:
		var m := MissiveLog.find(host.session.kernel.state, id)
		if m.is_empty():
			continue
		if String(m["kind"]) == "spy" or __attended_end(m) >= 0:
			host.session.clock.set_speed(0)
			host.session.clock.forget_banked()  # no day runs in a burst behind the report
			pending.append(id)
		else:
			if String(m["kind"]) == "monthly":
				# its title carries the month's parts (letter.title.monthly)
				host.session.publish_news(Msg.make("ui.shell.report_in", (m["title"] as Dictionary)["params"]))
			var from: Rect2 = host.news_ticker().get_global_rect() if host.news_ticker() != null \
				else Rect2(host.get_viewport_rect().size * 0.5, Vector2.ZERO)
			EnvelopeFlight.fly(host, from, __tab_rect(), false, host.session.kernel.data) \
				.landed.connect(host.tools.refresh_missive_badge)
	if not __one_stands():
		__next()


## Opens the oldest waiting report, if any; a sealed report calls back here.
## A restart or a fresh load can leave a stale id queued whose
## letter no longer exists, or exists under a coincidentally-reused id in a
## brand new state — skip any id that does not resolve, and do nothing at all
## once the state itself is gone (a reset always clears pending too,
## but this guard holds even if a caller somehow doesn't).
func __next() -> void:
	if host.session.kernel.state == null:
		return
	while not pending.is_empty():
		var m := MissiveLog.find(host.session.kernel.state, int(pending.pop_front()))
		if not m.is_empty():
			# Centred on the map panel, not the window — the active screen's own %MapPanel rect.
			if host.reign_screen() != null:
				host.report_popup().center_on(host.reign_screen().map_panel().get_global_rect())
			# Play may have been pressed while the last one flew to the tab:
			# a report always opens on a stopped clock.
			host.session.clock.set_speed(0)
			host.session.clock.forget_banked()
			if __attended_end(m) >= 0:
				host.battles.open_result_of_the_day(__attended_end(m))
			else:
				host.report_popup().open(m)
			host.session.send(&"mark_missives_seen", [int(m["id"])])   # seen in its dialog
			return


## Seal: the dialog shrinks into an envelope and flies to
## the tab, then the next waiting report (if any) opens.
func on_sealed(from: Rect2) -> void:
	var f := EnvelopeFlight.fly(host, from, __tab_rect(), true, host.session.kernel.data)
	f.landed.connect(func() -> void:
		host.tools.refresh_missive_badge()
		__next())


## A restart, a load or a fresh campaign discards any spy report waiting or
## open: its id may no longer exist in the
## new state, or a fresh state's own id could coincidentally collide with a
## stale pending one. Called from every handler that replaces host.session.kernel.state.
func reset() -> void:
	pending = []
	if host.report_popup() != null:
		host.report_popup().visible = false
	if host.battles.report_panel != null:
		host.battles.report_panel.hide()
