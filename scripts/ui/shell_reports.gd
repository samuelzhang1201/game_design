class_name ShellReports
extends RefCounted
## The spy reports waiting to open (spec 2026-09-28 §2): a spy's report stops the
## clock and opens the shell's report dialog, one at a time in id order; a
## receipt or a monthly report flies an envelope to the MISSIVE tab. GameShell
## makes one (`reports`) and reaches its dialog, tab and news bar through `host`.

## The shell whose dialog, tab and news bar these are.
var host: GameShell
## Spy reports waiting to open, oldest first.
var pending: Array = []


func _init(shell: GameShell) -> void:
	host = shell


## Asked again before each day of a frame: a spy's arrival (on_new_missives)
## can leave a report waiting mid-loop, and no further day runs once it does
## (spec 2026-09-28 §2 — the two-spies-in-one-frame case).
func none_waiting() -> bool:
	return pending.is_empty() and not host.report_popup().visible


## The MISSIVE tab's own rect, for both the receipt and the seal flight.
func __tab_rect() -> Rect2:
	return host.bottom_bar().button("MISSIVE").get_global_rect()


## New letters from a day's step (spec 2026-09-28 §2): a spy's report stops the
## clock and opens the dialog (one at a time, in id order); a receipt or a
## monthly report flies a small envelope from the news bar and interrupts
## nothing. Nothing here ever restarts the clock.
func on_new_missives(ids: Array) -> void:
	for id: int in ids:
		var m := MissiveLog.find(host.session.kernel.state, id)
		if m.is_empty():
			continue
		if String(m["kind"]) == "spy":
			host.session.clock.set_speed(0)
			host.session.clock.forget_banked()  # a stop banks no time (final review M6)
			pending.append(id)
		else:
			if String(m["kind"]) == "monthly":
				# The writer titles it "Steward's report — <month>, Year N" (letter.title.monthly).
				var title := Words.text(host.session.kernel.data, host.session.kernel.state, m["title"])
				host.session.publish_news(Words.say(host.session.kernel.data, host.session.kernel.state, "ui.shell.report_in", {"month": title.get_slice(" — ", 1)}))
			var from: Rect2 = host.news_ticker().get_global_rect() if host.news_ticker() != null \
				else Rect2(host.get_viewport_rect().size * 0.5, Vector2.ZERO)
			EnvelopeFlight.fly(host, from, __tab_rect(), false, host.session.kernel.data) \
				.landed.connect(host.refresh_missive_badge)
	if not host.report_popup().visible:
		__next()


## Opens the oldest waiting report, if any; a sealed report calls back here.
## A restart or a fresh load (fix round 1) can leave a stale id queued whose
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
			# Centred on the map panel, not the window (spec §2, fix round 1
			# finding 4) — the active screen's own %MapPanel rect.
			if host.current_screen != null and host.current_screen.has_method("map_panel"):
				host.report_popup().center_on(host.current_screen.map_panel().get_global_rect())
			# Play may have been pressed while the last one flew to the tab
			# (final review M6): a report always opens on a stopped clock.
			host.session.clock.set_speed(0)
			host.session.clock.forget_banked()
			host.report_popup().open(m)
			host.session.send(&"mark_missives_seen", [int(m["id"])])   # seen in its dialog
			return


## Seal (spec 2026-09-28 §2): the dialog shrinks into an envelope and flies to
## the tab, then the next waiting report (if any) opens.
func on_sealed(from: Rect2) -> void:
	var f := EnvelopeFlight.fly(host, from, __tab_rect(), true, host.session.kernel.data)
	f.landed.connect(func() -> void:
		host.refresh_missive_badge()
		__next())


## A restart, a load or a fresh campaign discards any spy report waiting or
## open (fix round 1, spec 2026-09-28 §2): its id may no longer exist in the
## new state, or a fresh state's own id could coincidentally collide with a
## stale pending one. Called from every handler that replaces host.session.kernel.state.
func reset() -> void:
	pending = []
	if host.report_popup() != null:
		host.report_popup().visible = false
