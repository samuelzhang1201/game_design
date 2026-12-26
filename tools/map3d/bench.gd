extends Node
## Frame time of the 3D MAP as the player sees it: the
## real GameRoot, the court, the 3D tab lit, the clock at 4x — at the near,
## close (300 m, where the ground fills the view), play (4,500 m), mid and far zoom with every layer on, then each layer off in turn to price
## it. Vsync off, so the numbers are the real cost. Exits 3 over budget.
##
## The clock is held short of the month's end (ShellDay.hold_clock_before_
## month_end): a completed month can roll a random event that stops the
## clock and swaps the screen away, freeing the very Map3DView being timed.
## This prices the real per-day clock cost paid every frame — NOT the
## month-end settlement itself (the tick, its report, an event firing): a
## settle hitch is invisible to this bench and needs its own measurement.
##
## The rows begin as a player comes to them: the title's sweep, the map's landing on the table and a
## zoom in with the wheel come first, unmeasured (not with --battle-arm, whose battle would be fought
## meanwhile). Without them the first row alone has the price of a leap from the start straight to the
## closest view in it. --zoom prices the way there.
##
## Each row is the MEDIAN over its frames, not a single mean (a
## single-run mean swings ±1.5 ms on a machine with the Godot
## editor, Blender and ComfyUI competing for the GPU) — a stray slow frame
## from another app skews a mean but barely moves a median. Mean and p95
## print alongside it so a fat tail is still visible. WORST and the exit
## code are the MEDIAN of the "all on" rows only. The 3D view's own GPU
## time and the window's total GPU time (also medians) separate "the
## Map3DView is expensive" from "something else on screen is" — but only
## where the driver has GPU timestamps: Forward+ on Metal has none, so on a
## Mac "gpu view" / "gpu root" read a flat 0.00 ms. That's
## expected there, not a broken measurement.
## macOS also caps a
## windowed Metal app at the display's refresh whatever the vsync mode, so
## on a 120 Hz Mac a frame never reads under ~8.33 ms: a row at that
## floor means "holds the refresh", not a cost. "cpu" is the CPU's share
## (scripts + the render thread's setup and viewports), which is what a
## pan regression shows up in.
##   Godot --path . res://scenes/tools/map3d/bench.tscn -- --size 3024x1964
##
## Flags:
##   --size WxH          the window to measure at; pass the tier's own
##                       `bench_size` or the gate means nothing (a WARNING prints).
##   --quality TIER      force a graphics tier (Map3DQuality.forced) BEFORE the
##                       view's first load, so the whole tier is worn. Default high.
##   --render-scale X    override just that tier's render_scale on top of it.
##   --out FILE          append every row (size, tier, label, median/mean/p95 ms,
##                       draw calls, primitives) to a CSV. It must land under
##                       tools/map3d/baselines/ or a scratch path — a bare CSV
##                       elsewhere under res:// is auto-imported as a Translation.
##   --layer heights|manors|military   lights that bottom-bar tab first (as
##                       tools/screens/snapshot_screen.gd takes it), so a theme's HUD and
##                       ground are priced. --layer houses is not a tab — the
##                       house clusters are always on — it only tags the rows and
##                       relies on the STOPS loop's own "near" framing (below).
##   --hour H            hold the map's sky at this hour, 0 to 24 (12 without it; 0 is
##                       the dead of night, with every fire and window lit). The sky
##                       turns in two or three minutes, so rows under a turning one
##                       would not be alike. --days and --load let it turn unless this is given.
##   --pan               measure a MOVING view instead of a still one (below).
##   --frame-cap N       run under the menus' frame-rate cap N (FrameCap; default 0,
##                       uncapped) to read the GPU's load under it, not a frame's cost.
##   --battle-arm ARM    stage a real FIELD battle of that arm (tools/screens/battle_stage.gd,
##                       as snapshot_screen's --battle-arm; e.g. foot), play it on at
##                       1x and frame it at each zoom; only the "all on" rows are
##                       measured (the battle must still be fought), each printing
##                       the battles' rounds so a row priced after the fight shows.
##   --battle-rounds N   with --battle-arm: play on until the battle has fought N rounds
##                       before the first row. Without it the near row prices the two
##                       lines standing off; a mixed fight costs more (try 3).
##   --march N           set N of the player's land regiments marching side by side
##                       through the frame, from its west side, at each zoom
##                       (the dust, the walking pieces).
##   --switch LAYER      price ONE layer inside each row instead of every layer in
##                       rows of their own: it goes on and off in turn, SWITCHES times
##                       each, and the row prints both medians and the middle of the
##                       pairs' differences. The machine drifts by more between rows
##                       than a small layer costs. FireShadows is the shadows of the
##                       fires (with --hour 0). RiteShow (with --battle-arm) is the royal
##                       banner's rite before the staged battle, the dearest of them: the king
##                       and a bearer riding out; the clock stands, as it does in play.
##   --wall TOWN         the crown has walled that town (GameState.town_walls): frames it as --at does,
##                       so that --switch Walls prices the wall as it stands.
##   --wall-up TOWN      price the wall GOING UP instead: over that town, the frames after each of
##                       its stages (Map3DTownWall.STAGES) at three heights, the slowest printed,
##                       beside as many frames in which nothing is built. Gates nothing.
##   --decree LAW        before each zoom's rows, decree LAW to a value other than
##                       the one decreed (LawDecrees.decree, no cost charged), so a
##                       decree's couriers are on the road while it is priced (a
##                       camp law sends one to each camp and each unit in the field).
##   --zoom              price a ZOOM instead of still poses: first the one every player
##                       makes, from the view a reign opens with (after the title's sweep
##                       down to it and the map's landing on the table) to the closest by
##                       notches of the wheel; then the camera goes from the farthest zoom to
##                       the closest over home, ZOOM_PASSES times. Each prints its slowest frames with the height they fell at;
##                       then the settled close poses. A cost only the first zooms pay is a
##                       first use (a pipeline, a batch made and kept).
##   --days N            price the STOPS of play instead: N days at top speed with the
##                       MILITARY tab lit, months' ends and battles included, the camera
##                       carried to another of the player's regiments every CARRY_FRAMES.
##                       Prints every frame over STOP_MS and what fell in it, then the
##                       counts. Gates nothing, always exits 0.
##   --load S            price the LOAD instead of a frame: S seconds of a reign are played
##                       at 4x, then, at the frame cap (60 without --frame-cap), each of
##                       LOAD_AT_M is held LOAD_S seconds with the clock stopped and at 4x,
##                       and the row says how much of one core the main thread took (its CPU
##                       time over the time that passed) and all threads together, and on a
##                       Mac the instructions a frame ran, which don't change with the
##                       processor's speed: compare two versions by them. A vsynced
##                       or capped frame waits for the rest, which a frame's time hides. Reads
##                       `ps -M` on a Mac and /proc on Linux. Gates nothing, always exits 0.
##   --sample DIR        with --load on a Mac: `sample` writes each row's call tree to DIR.
##
## STILL vs PAN. Without --pan the camera stands
## still for the whole row, so everything the view cuts once per camera pose —
## the output badges, the army counters, the kingdom names, the landmark marks,
## the hover pick and the HUD's own redraw — is computed on the row's first
## frame and never again: a still number prices the GPU and the clock, not the
## per-move CPU. `--pan` pans the ground a little EVERY measured frame (through
## the rig's own pan_by, the drag's path) and asks for a hover pick at a
## wandering pointer, so every one of those is paid per frame, as it is while
## the player drags the map. The pan OSCILLATES (PAN_PERIOD frames each way),
## so the framing — and therefore what is drawn — stays where the row put it.
## Pan rows carry " [pan]" in their label; a run is one or the other. A
## --layer run tags its rows with the layer too ("[manors]"), so one --out CSV
## can hold every run without two of them reading alike.

const FRAMES := 120
const WARM := 30
const BUDGET_MS := 8.0
const STOPS := [["near", "map3d_zoom_min_m"], ["close", "map3d_bench_close_m"], ["play", "map3d_bench_play_m"], ["mid", "map3d_bench_mid_m"],
	["far", "map3d_zoom_max_m"]]
## --pan: screen px of ground moved per frame, and how many frames each way
## before it turns back (so 120 frames end roughly where they began).
const PAN_PX := 8.0
const PAN_PERIOD := 15
## Kept below Calendar.DAYS_PER_TICK (30), with room to spare — see the
## ShellDay.hold_clock_before_month_end note at the top of this file.
const DAY_CEILING := 25
## The hour the sky is held at without --hour: the shadows are there and the fires are not.
const NOON := 12.0
## --switch: how many on / off pairs, and the frames timed in each half
## (after as many as a marching column takes to raise its whole cloud of dust again at 4x).
const SWITCHES := 16
const SWITCH_FRAMES := 24
const SWITCH_WARM := 45
const RITE := "RiteShow"
## --zoom: the frames one zoom takes (the same poses every run, however slow a frame is),
## how many zooms, the slowest frames printed of each, and the heights priced settled.
const ZOOM_FRAMES := 90
const ZOOM_PASSES := 3
const ZOOM_SLOWEST := 6
## --wall-up: the heights it is watched from, and the frames after each stage.
const WALL_UP_M := [300.0, 1000.0, 4500.0]
const WALL_UP_FRAMES := 120
## The wheel's zoom: a notch every so many frames, and how many.
const WHEEL_EVERY := 3
const WHEEL_NOTCHES := 30
## The frames a second the title's sweep and the landing before it are played in.
const OPENING_FPS := 60.0
const ZOOM_SETTLED_M := [100.0, 300.0, 1000.0, 4500.0]
## --days: a frame this long is printed; the frames before the first day, between two
## carries of the camera, and the distance it looks from.
const STOP_MS := 50.0
const DAYS_WARM := 600
const DAY_END_FRAMES := 15  ## the frames after a day's end in which the map takes it up
const CARRY_FRAMES := 900
const CARRY_M := 2500.0
## --load: the heights (the first has the regiments as figures, the second as symbols), the
## seconds a row settles and is read (at 4x six days, two whole spells of the weather, whose last
## day costs more than the others), and the speeds.
const LOAD_AT_M := [1000.0, 4500.0]
const LOAD_SETTLE_S := 4.0
const LOAD_S := 12.0
const LOAD_SPEEDS := [0, 4]

var _root: GameRoot
var _view: Map3DView
var _out := ""
var _rows: Array = []
## The tier this run was gated at (Map3DQuality.TIERS); "high" if --quality
## was not given. Recorded per row so --out rows from different tiers never
## get confused under one "current" label.
var _tier := "high"
## --pan: every measured frame pans the view and asks for a hover pick.
var _pan := false
## --at X,Y: frame this pack px instead of home (a wood, a range), so what
## stands there is priced
var _at := Vector2(-1, -1)
## --layer's bottom-bar tab ("" for none), tagged onto every row's label.
var _layer := ""
var _rig: Map3DCameraRig
## --decree's law ("" for none).
var _decree := ""
## --battle-arm's staged own unit ("" for none).
var _battle := ""
const BattleStage := preload("res://tools/screens/battle_stage.gd")
## --march's columns and --switch's layer ("" for none).
var _march := 0
var _switch := ""
var _rite_on := false
var _rites := 0  ## the rites played so far (--switch RiteShow)
## --wall's or --wall-up's town ("" for none).
var _wall := ""
## --zoom: when the frame now running began to draw and had drawn (usec).
var _draw_from := 0
var _draw_to := 0


## The tool's own session, provided on this node for every view under it.
var session: Session

func _ready() -> void:
	Kernel.check_writes = false  # a player's build does not run the write seal: its time is not the game's
	session = Session.make_on(self)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var size := Vector2i(2560, 1440)
	var args := OS.get_cmdline_user_args()
	var at := args.find("--size")
	if at >= 0 and at + 1 < args.size():
		var wh := args[at + 1].split("x")
		size = Vector2i(int(wh[0]), int(wh[1]))
	_pan = args.has("--pan")
	var ai := args.find("--at")
	if ai >= 0 and ai + 1 < args.size():
		var xy := args[ai + 1].split(",")
		_at = Vector2(float(xy[0]), float(xy[1]))
	var oi := args.find("--out")
	if oi >= 0 and oi + 1 < args.size():
		_out = args[oi + 1]
	var qi := args.find("--quality")
	var tier := args[qi + 1] if qi >= 0 and qi + 1 < args.size() else "high"
	_tier = tier
	Map3DQuality.forced = tier  # before GameRoot exists, so the view's first load wears it
	var mi := args.find("--march")
	if mi >= 0 and mi + 1 < args.size():
		_march = int(args[mi + 1])
	var si := args.find("--switch")
	if si >= 0 and si + 1 < args.size():
		_switch = args[si + 1]
	var di := args.find("--decree")
	if di >= 0 and di + 1 < args.size():
		_decree = args[di + 1]
	# a bench row reads the frame's own cost, never the player's cap — unless
	# --frame-cap N asks to price the cap itself (the GPU's load under it)
	var fi := args.find("--frame-cap")
	FrameCap.forced = int(args[fi + 1]) if fi >= 0 and fi + 1 < args.size() else 0
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_size(size)
	get_window().size = size
	for beat in session.kernel.data.chapter_events:
		beat.category = "bench"   # the story's events wait like the ambient ones: a talk would take the map being measured
	session.run(&"start_campaign", [42])
	if args.has("--days"):
		session.run(&"next_tick")  # the opening month, as a new reign has it: day 1 comes once
	for flag: String in ["--wall", "--wall-up"]:
		var wa := args.find(flag)
		if wa >= 0 and wa + 1 < args.size():
			_wall = args[wa + 1]
			_at = session.kernel.data.burgs[_wall].at
			if flag == "--wall":
				__work_on_wall(1.0)
	# --bal key=value (repeatable) overrides one balance.csv number for the run
	for i in args.size() - 1:
		if args[i] == "--bal":
			var kv := args[i + 1].split("=")
			if kv.size() == 2:
				session.kernel.data.balance[kv[0]] = float(kv[1])
	GameShell.stepwise_overlays = false
	var root := (load("res://scenes/game_root.tscn") as PackedScene).instantiate() as GameRoot
	_root = root
	add_child(root)
	# the realm as a new player sees it: dev mode, left on in this machine's settings, draws every realm's units
	root.settings().override_unsaved(false, false)
	DevMode.on = false
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for i in 4:
		await get_tree().process_frame
	root._switch_to(GameShell.State.COURT)
	root.current_screen.enter_court(null)
	var li := args.find("--layer")
	if li >= 0 and li + 1 < args.size():
		_layer = args[li + 1].to_lower()
		# "houses" is not a bottom-bar theme (MANORS/HEIGHTS/MILITARY are) — the
		# house clusters are always on, so there is no tab to light; the STOPS
		# loop below already frames "near" at map3d_zoom_min_m over the home
		# province, which is the closest bench zoom and where a cluster shows.
		if _layer != "houses":
			root._on_bottom_tab(args[li + 1].to_upper())
		for i in 4:
			await get_tree().process_frame
	session.clock.set_speed(4)
	var v: Map3DView = root.current_screen.map3d_view()
	if v == null or not v.is_loaded():
		push_error("the 3D map is not built — see tools/map3d/README.md")
		Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
		get_tree().quit(1)
		return
	_view = v
	_rig = v._rig
	var hi := args.find("--hour")
	var hour := float(args[hi + 1]) if hi >= 0 and hi + 1 < args.size() else NOON
	if hi >= 0 or not (args.has("--days") or args.has("--load")):
		Map3DDaylight.hold(hour)
	var bi := args.find("--battle-arm")
	if bi >= 0 and bi + 1 < args.size():
		_battle = BattleStage.stage(session, args[bi + 1])
		for i in 4:
			await get_tree().process_frame
		BattleStage.answer_pending(session)
		# the encounter stopped the clock: the battle plays on, as the recordings see it, but not under a rite
		session.clock.set_speed(0 if _switch == RITE else 1)
		var ni := args.find("--battle-rounds")
		var until := int(args[ni + 1]) if ni >= 0 and ni + 1 < args.size() else 0
		while not session.kernel.state.battles.is_empty() \
				and session.kernel.state.battles.all(func(b: Battle) -> bool: return b.rounds < until):
			await get_tree().process_frame
	# --weather KIND[,KIND] lays that weather over the map so the rain and snow are priced where they fall
	var wi := args.find("--weather")
	if wi >= 0 and wi + 1 < args.size():
		v._weather.set_override(args[wi + 1])
	var overrides := {}
	var ri := args.find("--render-scale")
	if ri >= 0 and ri + 1 < args.size():
		overrides["render_scale"] = args[ri + 1]
	# --tier column=value (repeatable) overrides one graphics_quality.csv value
	for i in args.size() - 1:
		if args[i] == "--tier":
			var kv := args[i + 1].split("=")
			if kv.size() == 2:
				overrides[kv[0]] = kv[1]
		v.set_quality(tier, overrides)
	var row := Map3DQuality.row(session.kernel.data, tier)
	var budget := row.bench_budget_ms
	if "%dx%d" % [size.x, size.y] != row.bench_size:
		print("WARNING: tier %s is gated at %s, not %dx%d" % [tier, row.bench_size, size.x, size.y])
	RenderingServer.viewport_set_measure_render_time(v._viewport.get_viewport_rid(), true)
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	print("renderer %s / %s, window %s, tier %s render_scale %.2f, camera %s, sky %s" % [RenderingServer.get_current_rendering_method(),
		RenderingServer.get_current_rendering_driver_name(), get_window().size, tier,
		Map3DQuality.merged(session.kernel.data, tier, overrides).render_scale,
		"PANNING (per-move CPU priced)" if _pan else "still (per-move CPU NOT priced)",
		"held at %.1f h" % hour if hi >= 0 or not (args.has("--days") or args.has("--load")) else "turning"])
	if args.has("--zoom"):
		await _measure_zoom()
		Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
		get_tree().quit()
		return
	if args.has("--wall-up"):
		await _measure_wall_up()
		Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
		get_tree().quit()
		return
	var dy := args.find("--days")
	if dy >= 0 and dy + 1 < args.size():
		await _measure_days(int(args[dy + 1]))
		Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
		get_tree().quit()
		return
	var lo := args.find("--load")
	if lo >= 0 and lo + 1 < args.size():
		var into := args.find("--sample")
		if fi < 0:
			FrameCap.forced = 60
			FrameCap.apply(60)
		await _measure_load(float(args[lo + 1]), args[into + 1] if into >= 0 and into + 1 < args.size() else "")
		Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
		get_tree().quit()
		return
	if _battle == "":  # a staged battle would be fought meanwhile
		await _open_as_a_player_does()
	var worst := 0.0
	for stop: Array in STOPS:
		if _battle != "":
			v.look_at_pack(Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, _battle, session.kernel.state)),
				session.kernel.data.bal(String(stop[1])))
		elif _at.x >= 0.0:
			v.look_at_pack(_at, session.kernel.data.bal(String(stop[1])))
		else:
			v.look_at_home(session.kernel.data.bal(String(stop[1])))
		_send_decree()
		_set_marching()
		worst = maxf(worst, await _measure("%s  all on" % stop[0]))
		if _switch != "":
			await _measure_switch(String(stop[0]))
			continue
		if _battle != "":
			print("  battles: %s" % str(session.kernel.state.battles.map(func(b: Battle) -> int: return b.rounds)))
			continue  # the fight is the row: no layer is priced away from it
		for layer: String in v.layer_names():
			v.set_layer_visible(layer, false)
			await _measure("%s  - %s" % [stop[0], layer])
			# Restore the LAYER's own tier value, not a hardcoded true: at low
			# (sun_shadows 0) that would turn shadows ON after pricing
			# them, and every row after "- Shadows" would be priced with shadows the
			# tier does not actually pay for.
			var restore := true
			if layer == "Shadows":
				restore = row.sun_shadows
			v.set_layer_visible(layer, restore)
	print("WORST %.2f ms (%.0f fps), budget %.2f ms (%s, %s)" % [worst, 1000.0 / worst, budget,
		tier, "pan" if _pan else "still"])
	_write_rows()
	Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
	get_tree().quit(0 if worst <= budget else 3)


## Times FRAMES frames after WARM warm-up ones, one sample per frame taken
## from the gap between successive process frames (not a single before/after
## total), so the row can report a distribution, not just its average.
## Returns the MEDIAN frame time in ms — the bench's "how expensive is this"
## number (see the top-of-file note on why median).
func _measure(plain_label: String) -> float:
	var label := plain_label + ("  [pan]" if _pan else "") + ("  [%s]" % _layer if _layer != "" else "") \
		+ ("  [battle]" if _battle != "" else "")
	for i in WARM:
		await get_tree().process_frame
		_root.day.hold_clock_before_month_end(DAY_CEILING)
		_stir(i)
	var view_rid := _view._viewport.get_viewport_rid()
	var root_rid := get_viewport().get_viewport_rid()
	var frame_ms := PackedFloat64Array()
	var view_gpu_ms := PackedFloat64Array()
	var root_gpu_ms := PackedFloat64Array()
	var cpu_ms := PackedFloat64Array()
	var calls := 0
	var prims := 0
	var t_prev := Time.get_ticks_usec()
	for i in FRAMES:
		await get_tree().process_frame
		_root.day.hold_clock_before_month_end(DAY_CEILING)
		_stir(i)
		var t_now := Time.get_ticks_usec()
		frame_ms.append(float(t_now - t_prev) / 1000.0)
		t_prev = t_now
		calls = maxi(calls, RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
		prims = maxi(prims, RenderingServer.get_rendering_info(
			RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))
		view_gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(view_rid))
		root_gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(root_rid))
		# the CPU's share of the frame: scripts (process) plus the render
		# thread's setup and both viewports' CPU work
		cpu_ms.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0
			+ RenderingServer.get_frame_setup_time_cpu()
			+ RenderingServer.viewport_get_measured_render_time_cpu(view_rid)
			+ RenderingServer.viewport_get_measured_render_time_cpu(root_rid))
	var median := _median(frame_ms)
	print("%-24s median %6.2f ms  mean %6.2f ms  p95 %6.2f ms  (%5.1f fps)  draw calls %4d  primitives %8d  gpu view %5.2f ms  gpu root %5.2f ms  cpu %5.2f ms"
		% [label, median, _mean(frame_ms), _percentile(frame_ms, 0.95), 1000.0 / median, calls, prims,
			_median(view_gpu_ms), _median(root_gpu_ms), _median(cpu_ms)])
	_rows.append([str(get_window().size.x) + "x" + str(get_window().size.y), _tier, label,
		median, _mean(frame_ms), _percentile(frame_ms, 0.95), calls, prims])
	return median


## --switch: the layer's price, by turning it on and off in turn within one stretch of frames.
func _measure_switch(stop: String) -> void:
	var halves: Array[PackedFloat64Array] = [PackedFloat64Array(), PackedFloat64Array()]
	for half in SWITCHES * 2:
		# on, off, off, on: a steady drift falls on both alike
		var on := half % 4 in [0, 3]
		__turn(on)
		_set_marching()  # back to the start: every half sees the same columns pass
		var ms := PackedFloat64Array()
		var t_prev := 0
		for i in SWITCH_WARM + SWITCH_FRAMES:
			await get_tree().process_frame
			_root.day.hold_clock_before_month_end(DAY_CEILING)
			_stir(i + half * (SWITCH_WARM + SWITCH_FRAMES))
			var t_now := Time.get_ticks_usec()
			if i >= SWITCH_WARM:
				ms.append(float(t_now - t_prev) / 1000.0)
			t_prev = t_now
		halves[0 if on else 1].append(_median(ms))
	__turn(true)
	var costs := PackedFloat64Array()
	for i in halves[0].size():
		costs.append(halves[0][i] - halves[1][i])
	print("%-24s on %6.2f ms  off %6.2f ms  %s costs %+5.2f ms (the pairs' middle half %+5.2f .. %+5.2f)" % [
		stop + "  switch", _median(halves[0]), _median(halves[1]), _switch, _median(costs),
		_percentile(costs, 0.25), _percentile(costs, 0.75)])


func __turn(on: bool) -> void:
	if _switch == "FireShadows":
		Map3DFireShadows.on = on
	elif _switch == RITE:
		__play_rite(on)
	else:
		_view.set_layer_visible(_switch, on)


## The king rides out with the royal banner before the staged unit's line, or the show is ended.
func __play_rite(on: bool) -> void:
	var units := _view._units
	if _rite_on and units.rite_show.riders().is_empty():
		push_error("the rite did not play: its row prices nothing")
	units.rite_show.finish()
	_rite_on = on
	if not on:
		return
	_rites += 1
	var row := BattleMapView.RiteShow.new()
	row.key = "bench:%d" % _rites
	row.kind = BattleKingsRite.BANNER
	row.king_code = _battle
	row.realm = units.ctx.repo.resolve_realm("player_realm")
	row.line_codes = [_battle]
	units.rite_show.apply([row] as Array[BattleMapView.RiteShow], units._build.pieces)


## The wall of --wall's town with this share of its days done.
func __work_on_wall(share: float) -> void:
	session.fixture(func(s: GameState) -> void:
		if not s.town_walls.has(_wall):
			TownWalls.begin(session.kernel.data, s, _wall)
		var wall := TownWall.edit_of(s, _wall)
		while wall.done < wall.days * share:
			wall.work(s.absolute_day()))


## --wall-up: at each height the frames with nothing to build, then those after each stage.
func _measure_wall_up() -> void:
	for at: float in WALL_UP_M:
		var stay := func(_i: int) -> void: _view.look_at_pack(_at, at)
		await _frames_of(WALL_UP_FRAMES * 3, stay)
		_print_zoom("nothing built", at, await _frames_of(WALL_UP_FRAMES, stay))
		for stage in range(1, Map3DTownWall.STAGES + 1):
			var share := float(stage) / Map3DTownWall.STAGES
			_print_zoom("stage %d" % stage, at, await _frames_of(WALL_UP_FRAMES, func(i: int) -> void:
				stay.call(i)
				if i == 5:
					__work_on_wall(share)))
		session.fixture(func(s: GameState) -> void: s.town_walls.clear())


## --zoom: ZOOM_PASSES zooms from the farthest to the closest, then the settled poses.
func _measure_zoom() -> void:
	RenderingServer.frame_pre_draw.connect(func() -> void: _draw_from = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void: _draw_to = Time.get_ticks_usec())
	var near := session.kernel.data.bal("map3d_zoom_min_m")
	var far := _rig.max_distance()
	print("script: input to the draw; draw: submitting it and any wait for the GPU; tiles: grass tiles laid in the frame; day: game days that ended in it")
	_print_zoom("wheel", _rig.start_distance(), await _open_as_a_player_does())
	for n in ZOOM_PASSES:
		var poses := PackedFloat64Array()
		for i in WARM:
			poses.append(far)
		for i in ZOOM_FRAMES:
			poses.append(far * pow(near / far, float(i + 1) / ZOOM_FRAMES))
		_print_zoom(str(n + 1), far, (await _frames_at(poses)).slice(WARM))
	print("SETTLED  %s, medians:" % _tier)
	for at: float in ZOOM_SETTLED_M:
		var poses := PackedFloat64Array()
		poses.resize(WARM + FRAMES)
		poses.fill(at)
		var frames := (await _frames_at(poses)).slice(WARM)
		var mid := {}
		for key: String in frames[0]:
			mid[key] = _median(PackedFloat64Array(frames.map(func(f: Dictionary) -> float: return f[key])))
		print(_zoom_line(mid))


## The way every player comes to the closest view: past the title, then in by the wheel; the frames of
## the wheel's zoom.
func _open_as_a_player_does() -> Array[Dictionary]:
	await _open_as_the_title_does()
	return await _frames_of(WHEEL_NOTCHES * WHEEL_EVERY, _turn_wheel)


## What a map has behind it when a player first turns the wheel: the title sweeps down to the first
## view with the HUD hidden, then the map is laid on the table (TableLanding), which takes no wheel yet.
func _open_as_the_title_does() -> void:
	var data := session.kernel.data
	var sweep := PackedFloat64Array()
	var frames := int(data.bal("ui_title_sweep_s") * OPENING_FPS)
	for i in frames:
		sweep.append(lerpf(data.bal("ui_title_distance_m"), _rig.start_distance(), float(i + 1) / frames))
	var hud := _view.get_node("Hud") as Control
	hud.visible = false
	await _frames_at(sweep)
	hud.visible = true
	var landing := PackedFloat64Array()
	landing.resize(int((data.bal("ui_landing_lift_s") + data.bal("ui_landing_carry_s")
		+ data.bal("ui_landing_settle_s") + data.bal("ui_landing_cross_s")) * OPENING_FPS))
	landing.fill(_rig.start_distance())
	await _frames_at(landing)


## One zoom's line and its slowest frames.
func _print_zoom(which: String, from_m: float, frames: Array[Dictionary]) -> void:
	var ms := PackedFloat64Array(frames.map(func(f: Dictionary) -> float: return f["ms"]))
	print("ZOOM %s  %s  %.0f m to %.0f m in %d frames: median %.1f ms, p95 %.1f ms, slowest:" % [
		which, _tier, from_m, frames[-1]["at"], frames.size(), _median(ms), _percentile(ms, 0.95)])
	frames.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["ms"] > b["ms"])
	for f: Dictionary in frames.slice(0, ZOOM_SLOWEST):
		print(_zoom_line(f))


## Frame `i` of the wheel's zoom: a notch in, over the middle of the map, every WHEEL_EVERY frames.
func _turn_wheel(i: int) -> void:
	if i % WHEEL_EVERY != 0:
		return
	for down: bool in [true, false]:
		var notch := InputEventMouseButton.new()
		notch.button_index = MOUSE_BUTTON_WHEEL_UP
		notch.pressed = down
		notch.position = Vector2(get_window().size) * 0.5
		notch.global_position = notch.position
		Input.parse_input_event(notch)


## --days: `days` played at top speed, a frame at a time. A stop's line says the day and
## its hour, whether the day was settling before and after it, whether it turned, how many
## frames ago the camera was carried, and the battles under way.
func _measure_days(days: int) -> void:
	var kernel := session.kernel
	_view.set_military(true)
	for i in DAYS_WARM:
		_root.day.hold_clock_before_month_end(DAY_CEILING)
		await get_tree().process_frame
	var mine: Array[Unit] = Units.regiments_of(kernel.data, kernel.data.resolve_realm("player_realm"), kernel.state)
	var from_day: int = kernel.state.absolute_day()
	var ms := PackedFloat64Array()
	var ends := PackedFloat64Array()  # the slowest frame of each day's end and of DAY_END_FRAMES after it
	var ending := 0
	var carried := 0
	while kernel.state.absolute_day() < from_day + days:
		if ms.size() % CARRY_FRAMES == CARRY_FRAMES - 1:
			var reg: Unit = mine[(ms.size() / CARRY_FRAMES) % mine.size()]
			_view.look_at_pack(Units.position_of(kernel.data, kernel.state,
				Units.row(kernel.data, reg.regiment_code, kernel.state)), CARRY_M)
			carried = ms.size()
		if session.clock.speed == 0:  # a battle asks: play on
			var asked: Dictionary = kernel.query(&"pending_decision")
			if not asked.is_empty():
				session.run(&"resolve_battle_decision", [String(asked["token"]), "continue"])
			session.clock.set_speed(4)
		var day: int = kernel.state.absolute_day()
		var settling := session.clock.settling
		var from := Time.get_ticks_usec()
		await get_tree().process_frame
		ms.append((Time.get_ticks_usec() - from) / 1000.0)
		if session.clock.settling or day != kernel.state.absolute_day():
			if ending <= 0:
				ends.append(0.0)
			ending = DAY_END_FRAMES
		if ending > 0:
			ends[-1] = maxf(ends[-1], ms[-1])
			ending -= 1
		if ms[-1] > STOP_MS:
			print("STOP %6.1f ms  day %d.%02d  settling %s > %s  day turned %s  camera carried %d frames ago  battles %d" % [
				ms[-1], kernel.state.absolute_day(), int(session.clock.day_progress * 100.0), settling, session.clock.settling,
				day != kernel.state.absolute_day(), ms.size() - carried, kernel.state.battles.size()])
	var over := func(limit: float) -> int:
		return Array(ms).filter(func(m: float) -> bool: return m > limit).size()
	print("DAYS  %s  %d days, %d frames: median %.1f ms, p99 %.1f ms, slowest %.1f ms; over 33 ms %d, 50 ms %d, 100 ms %d" % [
		_tier, days, ms.size(), _median(ms), _percentile(ms, 0.99), _percentile(ms, 1.0),
		over.call(33.0), over.call(50.0), over.call(100.0)])
	print("ENDS  the slowest frame of each day's end: median %.1f ms, p90 %.1f ms, slowest %.1f ms; over 16.7 ms %d of %d" % [
		_median(ends), _percentile(ends, 0.9), _percentile(ends, 1.0),
		Array(ends).filter(func(m: float) -> bool: return m > 16.7).size(), ends.size()])


## --load: `played` seconds of a reign at 4x, then a row for each height and speed.
func _measure_load(played: float, sample_dir: String) -> void:
	await _play(played, 4, false)
	print("LOAD  %s, day %d, capped at %d fps" % [_tier, session.kernel.state.absolute_day(), Engine.max_fps])
	for at: float in LOAD_AT_M:
		for speed: int in LOAD_SPEEDS:
			session.clock.set_speed(speed)
			_view.look_at_home(at)
			await _play(LOAD_SETTLE_S, speed)
			if sample_dir != "":
				OS.create_process("/usr/bin/sample", [str(OS.get_process_id()), str(int(LOAD_S) - 2), "-file",
					"%s/load_%d_%dx.txt" % [sample_dir, int(at), speed]])
			var was := _cpu_s()
			var done := _instructions()
			var from := Time.get_ticks_usec()
			var frames := await _play(LOAD_S, speed)
			var passed := (Time.get_ticks_usec() - from) / 1000000.0
			var now := _cpu_s()
			print("LOAD  %5.0f m  %-13s  main thread %5.1f %% of a core, %5.2f ms a frame  all threads %5.1f %%, %5.1f M instructions a frame  %5.1f fps" % [at,
				"clock stopped" if speed == 0 else "at %dx" % speed, (now.x - was.x) / passed * 100.0, (now.x - was.x) / frames * 1000.0,
				(now.y - was.y) / passed * 100.0, (_instructions() - done) / 1000000.0 / frames, frames / passed])


## Plays `seconds` at `speed`, through whatever asks; the frames that took. A row is `held` short of
## the month's end, so that no row has a settlement in it that the next one lacks.
func _play(seconds: float, speed: int, held := true) -> int:
	var frames := 0
	var until := Time.get_ticks_usec() + int(seconds * 1000000.0)
	while Time.get_ticks_usec() < until:
		if held:
			_root.day.hold_clock_before_month_end(DAY_CEILING)
		if session.clock.speed != speed:  # a battle asks: play on
			var asked: Dictionary = session.kernel.query(&"pending_decision")
			if not asked.is_empty():
				session.run(&"resolve_battle_decision", [String(asked["token"]), "continue"])
			session.clock.set_speed(speed)
		await get_tree().process_frame
		frames += 1
	return frames


## CPU seconds this process has used: x its main thread, y all of them.
func _cpu_s() -> Vector2:
	if OS.get_name() == "Linux":
		var pid := OS.get_process_id()
		return Vector2(_proc_s("/proc/self/task/%d/stat" % pid), _proc_s("/proc/self/stat"))
	var pid := str(OS.get_process_id())
	var threads: Array = []
	OS.execute("ps", ["-M", "-p", pid], threads)
	var whole: Array = []
	OS.execute("ps", ["-o", "time=", "-p", pid], whole)
	return Vector2(_clock_s(String(threads[0]).get_slice("\n", 1)), _clock_s(whole[0]))  # its first thread's row


## The processor instructions all threads have run so far; 0 where it cannot be read (not a Mac).
func _instructions() -> float:
	if OS.get_name() != "macOS":
		return 0.0
	var out: Array = []
	OS.execute("python3", [ProjectSettings.globalize_path("res://tools/map3d/instructions.py"), str(OS.get_process_id())], out)
	return String(out[0]).to_float() if not out.is_empty() else 0.0


## The times written in `row` as minutes:seconds, added up: `ps -M` gives a thread's system and user time.
func _clock_s(row: String) -> float:
	var s := 0.0
	for word in row.strip_edges().split(" ", false):
		var parts := word.split(":")
		if parts.size() == 2 and parts[0].is_valid_int() and parts[1].is_valid_float():
			s += parts[0].to_float() * 60.0 + parts[1].to_float()
	return s


func _proc_s(path: String) -> float:
	var fields := FileAccess.get_file_as_string(path).get_slice(") ", 1).split(" ")
	return (fields[11].to_float() + fields[12].to_float()) / 100.0  # utime and stime, in ticks of 1/100 s


## One frame at each of `distances` over home: what each took and drew.
func _frames_at(distances: PackedFloat64Array) -> Array[Dictionary]:
	return await _frames_of(distances.size(), func(i: int) -> void: _view.look_at_home(distances[i]))


## `count` frames, before each of which `move` is called with its number: what each took and drew.
func _frames_of(count: int, move: Callable) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var sward := _view._world.get_node("Sward") as Map3DLayerSward
	await get_tree().process_frame
	for i in count:
		_root.day.hold_clock_before_month_end(DAY_CEILING)
		var tiles := _sward_tiles(sward)
		var day := session.kernel.state.absolute_day()
		var from := Time.get_ticks_usec()
		move.call(i)
		await get_tree().process_frame  # the frame posed above is over, and the counts are its own
		var ms := (Time.get_ticks_usec() - from) / 1000.0
		var drew := _draw_from >= from  # a headless run draws nothing: all of it is script
		out.append({"ms": ms, "at": _view.context().cam.distance, "script": (_draw_from - from) / 1000.0 if drew else ms,
			"draw": (_draw_to - _draw_from) / 1000.0 if drew else 0.0,
			"calls": float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)),
			"prims": float(RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)),
			"msaa": float(_view._viewport.msaa_3d), "day": float(session.kernel.state.absolute_day() - day),
			"tiles": float(_sward_tiles(sward).keys().filter(func(id: int) -> bool: return not tiles.has(id)).size())})
	return out


## The grass tiles standing, by instance id.
func _sward_tiles(sward: Map3DLayerSward) -> Dictionary:
	var out := {}
	for level in sward._levels:
		for tile: MeshInstance3D in level.tiles.values():
			if tile != null:
				out[tile.get_instance_id()] = true
	return out


func _zoom_line(f: Dictionary) -> String:
	return "  %7.0f m  %6.1f ms  (script %6.1f, draw %6.1f)  draw calls %5d  primitives %8d  tiles %3d  day %d  msaa %s" % [
		f["at"], f["ms"], f["script"], f["draw"], f["calls"], f["prims"], f["tiles"], f["day"], ["off", "2x", "4x", "8x"][int(f["msaa"])]]


## --march: the columns stood west of the camera's target and sent east through it.
func _set_marching() -> void:
	if _march <= 0:
		return
	var repo := session.kernel.data
	var at := _view.context().to_pack(_view.context().cam.target)
	session.fixture(func(st: GameState) -> void:
		var n := 0
		for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm")):
			var code := r.regiment_code
			if n >= _march or r.is_naval or not st.regiments.has(code):
				continue
			@warning_ignore("integer_division")  # ranks of four
			var off := Vector2(-4.0 - float(n / 4) * 5.0, (float(n % 4) - 1.5) * 3.0)
			var m := MapCoords.pack_to_metres(repo, at + off)
			var e := Regiment.edit_of(st, code)
			e.x_m = m.x
			e.y_m = m.y
			ArmyRoute.set_march(repo, st, code, at + off + Vector2(400.0, 0.0))
			Regiment.edit_of(st, code).march.unset("departure")  # struck camp already
			n += 1)


## --decree: the law decreed to its first allowed value other than the one
## decreed (a range's next step), its couriers dispatched as an order's are.
func _send_decree() -> void:
	if _decree == "":
		return
	var d := LawSystem.def(session.kernel.data, _decree)
	if d == null:
		push_error("bench: no law " + _decree)
		return
	var was := LawSystem.decreed(session.kernel.data, session.kernel.state, _decree)
	var to := ""
	if d.is_range():
		to = str(int(was) + 1 if int(was) < d.highest else int(was) - 1)
	else:
		for v in d.options:
			if v != was:
				to = v
				break
	var sent: Array = session.fixture(func(st: GameState) -> Variant: return LawDecrees.decree(session.kernel.data, st, _decree, to))
	print("decree %s %s -> %s: %d couriers sent, %d on the road" % [_decree, was, to, sent.size(),
		session.kernel.state.couriers.size()])


## --pan's per-frame work, through the view's own public seams: the rig's
## pan_by (what a left-drag calls) and the picker's request (what a pointer move
## calls, picked once a frame in Map3DView._process). Nothing when --pan is
## off.
func _stir(i: int) -> void:
	if not _pan or _view == null:
		return
	if _rig != null:
		@warning_ignore("integer_division")  # whole pan periods, so the sweep turns round
		var dir := 1.0 if int(i / PAN_PERIOD) % 2 == 0 else -1.0
		_rig.pan_by(Vector2(PAN_PX, PAN_PX * 0.4) * dir)
	# a pointer wandering over the view, so the hover picks something new
	var t := float(i) * 0.11
	_view._picker.request(Vector2(_view.size.x * (0.5 + 0.25 * cos(t)),
		_view.size.y * (0.5 + 0.25 * sin(t))))


func _mean(xs: PackedFloat64Array) -> float:
	var total := 0.0
	for x: float in xs:
		total += x
	return total / float(xs.size())


func _median(xs: PackedFloat64Array) -> float:
	return _percentile(xs, 0.5)


func _percentile(xs: PackedFloat64Array, p: float) -> float:
	if xs.is_empty():
		return 0.0
	var sorted := xs.duplicate()
	sorted.sort()
	var i := clampi(int(round(p * float(sorted.size() - 1))), 0, sorted.size() - 1)
	return sorted[i]


## Appends this run's rows to --out (CSV; a header when the file is new).
func _write_rows() -> void:
	if _out == "":
		return
	var path := _out if _out.is_absolute_path() else ProjectSettings.globalize_path("res://" + _out)
	var fresh := not FileAccess.file_exists(path)
	var f := FileAccess.open(path, FileAccess.READ_WRITE if not fresh else FileAccess.WRITE)
	if f == null:
		push_error("bench: cannot write " + path)
		return
	f.seek_end()
	if fresh:
		f.store_line("size,tier,label,median_ms,mean_ms,p95_ms,draw_calls,primitives")
	for r: Array in _rows:
		f.store_line("%s,%s,\"%s\",%.3f,%.3f,%.3f,%d,%d" % r)
	f.close()
