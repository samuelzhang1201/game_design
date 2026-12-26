extends Node
## Render one gameplay screen to a PNG — the court by default — drawn exactly
## as the game draws it, so a UI change can be looked at without playing to it.
##
## Runs as a scene with a session of its own (Session.make_on); needs the real renderer, so
## a window opens for a moment:
##   /Applications/Godot.app/Contents/MacOS/Godot --path . res://scenes/tools/snapshot_screen.tscn \
##     -- --out /tmp/court.png [--screen court] [--seed 42]

## The game's design viewport. --scale reproduces what a window that many
## times larger actually shows: project.godot stretches with canvas_items, so
## the game draws at the WINDOW resolution with the canvas scaled — text and
## every drawn line come out at full resolution and only bitmaps are
## resampled. Scaling the screen itself, rather than blowing the finished PNG
## up afterwards, is the difference between a shot that shows the real
## sharpness and one that makes everything look equally soft.
const WIDTH := 1280
const HEIGHT := 720

const SCENES := {
	"court": "res://scenes/screens/court.tscn",
	"conversation": "res://scenes/screens/conversation.tscn",
	"main_menu": "res://scenes/screens/main_menu.tscn",
	# The whole game: GameRoot owns the top bar, the bottom tab strip and the
	# ticker, so anything outside a screen's own frame only shows here.
	"root": "res://scenes/game_root.tscn",
}

## --battle-case encounter: real contact and its saved first-encounter pause.
## --battle-case militia: the main raid host invests an empty crown town, which
## raises its militia (BattleStage.stage_militia); with --zoom3d framed on it.
## --battle-case militia_fight: the same, then the days run until the siege's
## assault is fought, so the militia stands in its battle (--speed plays it on).
## --battle-case siege_eve: two of the king's regiments stand near a walled enemy town he knows of;
## crown_siege: they have lain before it for some days (BattleStage.stage_crown_siege). Without
## --war-piece it is the near regiment's piece, whose march siege_eve draws to the town; `--town siege`
## opens the town's card.
## --battle-case field: the same contact, the notice then acknowledged through
## the session, so the battle stands with no window over it (the WAR ROOM's task block);
## every later contact notice too (a field battle's columns meet days on), each
## starting the clock again under --battle-arm.
## --battle-arm ARM stages a FIELD battle of that arm (code suffix, e.g. foot): the
## first own unit with open dry ground off its camp leaves it for there, the
## first such foe 1 km beyond; with --zoom3d and no --at3d the 3D map frames it.
## --battle-apart KM (with --battle-arm, and --speed to play on) puts the foe KM off and sends the unit
## marching toward him, so a run shows them come in sight, draw up and close.
## --battle-raise ARM first raises a unit of that arm through the recruitment order
## (BattleStage.raise; its code ends in the --battle-arm suffix) and --battle-foe SUFFIX
## picks the foe by its own suffix (an arm no realm fields fights their foot).
const BattleStage := preload("res://tools/screens/battle_stage.gd")
var _battle_case := ""
var _battle_arm := ""
var _battle_raise := ""
var _battle_foe := ""
var _battle_apart := 1  ## --battle-apart KM
var _battle_skip := 0  ## --battle-skip N: the field battle stands on the N-th next usable ground (BattleStage.stage)
var _battle_frame := false
## --battle-king: the king rides with the staged unit, as he does when he follows it, so the parley stops for him and
## its window opens over the field (BATTLE_PARLEY.md §6) instead of the commander answering.
var _battle_king := false
## --duel-fate FATE (with --battle-king): the loser's fate drawn from FATE alone (every other row of
## duel_fates.csv weighs nothing this run, as --bal overrides a balance value), and the parley window's
## first champion is sent by a real click, so the duel is fought and its show plays on the field.
var _duel_fate := ""
## --duel-at F (with --duel-fate): the click waits until frame F, so --also can shoot the choice window
## standing before it is answered (default 0: as soon as its options stand).
var _duel_at := 0
var _duel_sent := false
## --envoys ANSWER (with --battle-king): the parley window's answer to the envoys (a choice of
## BattleEnvoys: accept, offer:truce, offer:leave, offer:pay, refuse; offer:pay is whatever sum the
## window offers), sent by a real click from frame --duel-at on; the result is read for
## ENVOYS_READ_FRAMES, then "Go on" is clicked. Without it --duel-fate gives them no terms.
var _envoys := ""
var _envoys_read := -1  ## the frame "Go on" is clicked at, -1 for none
const ENVOYS_READ_FRAMES := 90
## --rite ANSWER (with --battle-king): no terms and no champion, then the king's rite by real clicks from
## frame --duel-at on: `wait` leaves its window standing, `raise` opens the men who may be raised,
## `raise_*` raises the first of them, and pray, banner, strike and pass are its other answers. Each window
## stands RITE_FRAMES before its click, so that --also can shoot them all in one run.
var _rite := ""
var _rite_next := -1  ## the frame of the next click of the rite, -1 until its window stands
const RITE_FRAMES := 120
var _battle_save := ""
var _battle_reinforce := -1  ## --battle-reinforce F: at frame F a late unit for each side (BattleStage.reinforce)
var _battle_own := ""
var _group_evidence := ""
var _frozen_options: Dictionary = {}
var _frozen_file_hash := ""
var _frozen_raw_hash := ""
var _frozen_loaded_hash := ""
var _capture_started_ms := 0

var _out := "user://screen_snapshot.png"
var _screen := "court"
var _seed := 42
var _scale := 2.0
## --resolution WxH renders through the REAL window instead of a SubViewport,
## so the project's own window/stretch settings apply — content scale, font
## oversampling, the canvas texture filter, all of it. A SubViewport plus a
## scaled Control looks similar and is NOT the same path: it cannot show what
## a fractional window size does to the game.
var _res := Vector2i.ZERO
var _viewport: SubViewport
var _frames := 0
var _root: GameRoot = null
## --layer manors|heights lights that bottom-bar tab once
## the root is up, so a shot can show a thematic view and its left column.
var _layer := ""
## --laws-page economy|politics|military (with --layer laws): the laws screen's page.
var _laws_page := ""
## --laws-decree LAW=VALUE@DAYS (with --layer laws): decree that law, then run DAYS days, so the
## screen shows a decree part-way home.
var _laws_decree := ""
## --speaker <portrait_id> stands that courtier up at the talk sheet on the
## conversation screen (their beat of this month's report when they have one,
## else a stand-in line), which is the only way a shot can show the sheet and
## the figure over it — the screen otherwise boots to the map.
var _speaker := ""
## --event <event_id> fires that event by id, as the pending event its
## presenter brings, and opens the conversation screen on it, which is the only
## way to look at a chapter beat — its title, its painting and its choices —
## as the game draws it.
var _event := ""
## --debate 1|2 lets the Marshal and the Steward fall out over a levy and opens the
## conversation screen on the first's page or the other's answer.
var _debate := 0
## --narration N opens the conversation screen on page N (1 the first) of the
## opening narration, its two busts over the sheet.
var _narration := 0
## --council also opens the council column beside the talk (the map, and the
## sheet over it, narrower).
var _council := false
## --pose <code> (with --speaker or --event) stands the person at the sheet in
## that pose (a talk_poses.csv code) instead of the one their beat opens with,
## so a pose's installed picture, or the one it falls back to, can be seen in
## place.
var _pose := ""
## --tab 0|1|2 (with --speaker) opens the person's card in the left column on
## its BIO / SKILLS / TIES page, as a click on their name and then the tab does.
var _tab := -1
## --manor <code|label|cell id> opens that manor's card in the left column
## (its fields and order buttons) and centres the map on it.
var _manor := ""
## --realm CODE opens that realm's page in the left column ("player_realm": the crown's own).
var _realm_page := ""
## --house FAMILY opens that house's page in the left column; with --house-dues GOLD it
## owes that much first, the Steward has written of it, and its log holds several entries.
var _house := ""
var _house_dues := 0
## --person ID (with --screen root) opens that person's own page over the map, as their name on
## a house's page does; --person-press CODE,CODE presses those of its orders in turn (a key of
## PersonOrders.BUTTONS).
var _person := ""
var _person_press := PackedStringArray()
## --lang zh draws the shot in that language, whatever the player's settings say.
var _lang := ""
## --town CODE selects that settlement as a click on the map does and opens
## its card in the left column; --hover-icon N then rests the pointer, by
## real mouse-motion events, on the Nth control of that card that carries a
## tooltip (0 the first), so the shot shows the tooltip as the player sees it.
var _town := ""
## --wall DAYS (with --town): the crown has paid to wall that town, and so many days of the work are done.
var _wall := -1
## --regiment CODE opens that regiment's card in the left column ("first":
## the player's first land regiment), as a click on its piece does.
var _regiment := ""
var _hover_icon := -1
var _hover_target: Control
## --build <building> begins that building on the shot's manor (with
## --manor), so the slot row shows a work; --speed N lights the clock.
var _build := ""
## --idle BUILDING (with --manor; "first" names the crown's first manor): that
## building is stood up and left IDLE (its inputs unpaid), so the slot shows
## its "idle" word in CardWarn.
var _idle := ""
var _speed := -1
## --click3d fx,fy (with --screen root: the court opens on the 3D map when it
## is built) clicks the 3D map
## at that share of its size, so a shot shows the pick: the card in the
## left column and the province's gold outline.
var _click3d := Vector2(-1, -1)
## --box3d fx0,fy0,fx1,fy1[,shift][,hold] (repeatable): a REAL left drag across
## the 3D map from one window share to another, a few frames apart, Shift held
## (adding to the selection) or the button kept down (the box in the shot).
var _box3d: Array = []
## --hover3d fx,fy (with --screen root) hovers the 3D map there: the country
## card in the left column, the kingdom's wider outline, a town's name.
var _hover3d := Vector2(-1, -1)
## --bal key=value overrides one balance.csv number for the shot (repeatable)
## — for bracketing a look value before it is written to the table.
var _bal: Dictionary = {}
## --pal key=#hex overrides one terrain_palette.csv colour for the shot (repeatable)
var _pal: Dictionary = {}
## --set TARGET:PROP=VALUE overrides one LOOK value for the shot (repeatable),
## for bracketing an inspector value before it is set in the editor. TARGET is
## a res:// resource (set before anything instances it: a .tres material or
## the world's Environment) or the name of a node in the 3D world (set as the
## camera is framed, so it needs --zoom3d); VALUE is parsed by str_to_var
## ("0.5", "Color(0.2, 0.3, 0.4, 1)"), or loaded when it is a res:// path
## (a texture for a sampler uniform). Material uniforms are
## shader_parameter/NAME.
var _sets: Array = []
## --war-exec res://x.gd: a scratch script for a room variant that a property
## cannot express (a light added, a mesh laid): `X.new().apply(view)` once the
## room is open and its sheet laid, before the --set values. Variants only —
## what is picked is then authored in the scene through the editor.
var _war_execs: Array[String] = []
## The resources --set changed, held so the cache keeps the changed copy
## (a resource nothing holds is freed, and the next load reads the file).
var _held: Array[Resource] = []
## --zoom3d M (with --screen root) frames the capital M metres away.
## --quality TIER wears that graphics tier (Map3DQuality.forced), as bench.gd.
var _zoom3d := -1.0
var _yaw3d: float = 0.0
## --at3d x,y (with --zoom3d) frames that pack pixel instead of the capital.
var _at3d := Vector2(-1, -1)
## --hour H holds the 3D map's own time of day (0..24, Map3DDaylight): 12 noon, 19 the
## low sun, 0 midnight.
var _hour := -1.0
## --weather KIND (with --screen root) lays that weather over every province on
## the 3D map — the look only, the kernel's
## weather is untouched.
var _weather := ""
## --march3d fx,fy (with --screen root) plays the player's march:
## a left click on the first regiment's
## piece opens its orders, MARCH is chosen, the pointer is put at that share of
## the 3D map (the aim's ruler follows it); with --march-confirm a left click
## there opens the confirm panel (MarchConfirmPanel), and --march-commit then
## clicks its Confirm. --march-via "fx,fy;fx,fy" clicks those shares first,
## each followed by a real click on the panel's Add waypoint;
## --march-bend fx,fy then grabs the middle of the
## route's last leg and drags it there with the left button held. --shot-frame N waits
## N frames before the shot (default 40), so a run with --speed can show the
## piece walking; without --speed the clock stays stopped and nothing moves.
var _march3d := Vector2(-1, -1)
## --march-at F: the frame the --march3d clicks begin (default 14) — later
## when the world is still loading its pieces.
var _march_at := 14
var _march_confirm := false
## --march-commit (with --march-confirm): click Confirm on the confirm panel.
var _march_commit := false
var _march_via: Array = []
var _march_bend := Vector2(-1, -1)
## --dev: the 3D map in DEV MODE (every realm's regiments) for this shot only —
## the view's switch, never GameRoot's, which would write the player's settings.
var _dev := false
## --pause-menu (with --screen root): opens the pause menu at frame 20, as the
## MENU button does, to set it beside the title screen's
## (the two are one menu).
var _pause_menu := false
## --title (with --screen root): stays on GameRoot's own title screen, the menu
## as the player meets it (GameRoot hands it its settings rows; --screen
## main_menu shows the bare scene without them).
var _title := false
## --title-click ROW@F (with --title): at frame F a real left click on the title
## menu's row ROW (StartGame, LoadGame, ...) — Take the Throne or Continue the
## Chronicle, so --also can follow the sweep and the landing.
var _title_click := ""
var _title_click_frame := -1
## --council-click N@F (with --screen root): at frame F a real left click on the
## Nth councillor's miniature by the council seal (0 the nearest the seal), so
## the shot shows the audience it opens; --council-hover N@F
## rests the pointer on it instead, for its tooltip.
var _council_click := -1
## --click-reply N@F (with --screen root): at frame F a real left click on the
## conversation stage's Nth option (0 the first) — the opening narration's
## "I am ready", an event's choice. N@F1,F2,… clicks again at each later frame
## (the opening narration's Continue, page after page).
var _reply_click := -1
var _reply_click_frame := -1
var _reply_click_more: Array[int] = []
var _council_click_frame := -1
var _council_hover := false
## --look3d x,y,M,F (with --screen root) frames pack px (x,y) M metres away at
## frame F — after an order, to follow its courier from the capital.
## Repeatable: each --look3d reframes at its own frame (aim far, then shoot near).
var _look3d := PackedFloat32Array()
## --click-courier F (with --screen root) left-clicks, as a player would, the
## first courier drawn inside the 3D map at frame F and prints the card the
## left column then shows.
var _click_courier := -1
## --trace-couriers (with --screen root): every frame while a courier rides or
## the clock runs, print the day, the day's share, each courier's kernel spot
## and where he is DRAWN, and his regiment's drawn spot — the courier's pace
## and the column's start read off the running window.
var _trace_couriers := false
## --supply-flow DX,DY (with --screen root): the player's first land regiment
## marches DX,DY pack px from where it stands with a FLOWING supply line from
## the realm's capital (the state set directly, for a shot of the line);
## prints where it stands, for --look3d. --supply-flow-piece PIECE takes the
## first whose 3D piece (army_art.csv) is PIECE instead, e.g. infantry.
var _supply_flow := Vector2.INF
var _supply_flow_piece := ""
var _supply_flow_code := ""
## --follow3d M,F (with --supply-flow) frames that regiment's DRAWN piece M
## metres away every frame from frame F, so the ground runs under a held
## piece and its feet can be judged against it.
var _follow3d := PackedFloat32Array()
## --supply-front (with --screen root): the player's first land regiment with a
## realm town AHEAD of it gets a line from that town, and the kernel's day step
## breaks it — the card, folio and slip words.
var _supply_front := false
var _supply_front_reg := ""   # --supply-front-reg CODE: that regiment instead of the first with a town ahead
var _supply_front_before := false   # --supply-front-before: the same line left FLOWING (before the day step breaks it)
var _shot_frame := 40
## The Missive board and spies, all with --screen root:
## --quiet drops the chapter's scheduled beats, rolls no random event and runs the
## reign's opening tick (as a new game does), so a
## run can play whole months without the council taking the screen.
var _quiet := false
## --spy3d x,y[;x,y…] sends a spy to each PACK px as the player does: the view
## looks at the point, a real right click at the view's centre opens
## SpyOrderMenu, and its row is chosen (hide, then id_pressed — PopupMenu's
## own order). One point every 4 frames from frame 26. --spy-menu-only stops
## at the first open menu, for a shot of it.
var _spy3d: Array = []
var _spy_menu_only := false
## --play-days N (with --speed) plays the clock after the orders until N days
## have passed, pressing Seal (a real click) on each spy report and play again
## after it, as the player would; then the clock stops.
var _play_days := -1
## --missives COL, once the play is done: a real click on the MISSIVE tab,
## then on the first letter of column COL; --show-on-map then presses the
## desk's Show on map.
var _missives := ""
var _show_on_map := false
## --ledger LENS (with --screen root): the LEDGER through real clicks — its
## tab, then the lens chip (a ledger_lenses.csv id: all, economy, war, court,
## intelligence). --ledger-open CODE then opens that province and
## --ledger-select ID selects that star (its web framed) — both by emitting
## the view's drill_requested, what a double click on the star emits, not by
## a real double click. --ledger-search TEXT clicks the search box and types
## TEXT into it key by key (its list of matches shown); --ledger-search-pick
## then presses Enter. The moment is `ledger`, once the chart has settled.
## --ledger-menu ID opens the orders of that star, as a right click on it does; --factor-stock N has the
## factor hold that much of the crown's civil goods, so that his price is low.
var _ledger_menu := ""
var _factor_stock := 0
var _ledger := ""
var _ledger_search := ""
var _ledger_search_pick := false
var _ledger_open := ""
var _ledger_select := ""
## --war-room (with --screen root): the WAR ROOM through real input — its tab,
## then --war-sheet N lays that sheet (WarRoomView.swap_to; the later steps wait
## until it is laid and the roll is over), --war-zoom M leans the camera to M
## metres (on --war-piece's place when given, or --war-focus CODE's, which
## centres on that piece without clicking it), --war-piece CODE
## clicks that regiment's piece (a chalk ring, its card) or, with
## --war-focus-px x,y leans in on that pack point instead of a piece;
## --war-hover fx,fy rests the pointer at that share of the view (a real
## motion) until the hover slip is up; --war-drag fx,fy (a share of the view)
## DRAWS the selection's march there:
## the piece clicked (or the --war-box selection kept), the blue row's arrow
## slot clicked, then a real left drag from the selection along a bent path to
## that point (the blue arrow, then its confirm panel; --war-supply then
## clicks the nearest lit town on the table, the bold dashed gold road
## following; --war-supply-list opens the Supply from list for real and
## prints its rows; --war-commit clicks its Confirm, so the drafts are pencilled;
## --war-edit then clicks the regiment's draft pennant and its Edit route…,
## reopening the confirm with the pending blue arrow). --war-spread N stands
## N land regiments side by side in the field near the focus before the room
## opens and --war-box clicks the blue crayon and drags a real box round them. --war-hint seeds a
## spy report of foreign men near the focus (the red ants); --war-plan-select
## first|hint clicks the first supposed piece or intel hint (the red
## selection). --war-plan-draw takes "side:kind,fx1,fy1,fx2,fy2" (side red or
## blue, blue when left out), several joined by ';'. --war-folio
## full|DRILL|arm:ARM|explode holds the docked book up by its + (a real
## click) and then opens its drill, an arm or presses Take apart — it says so
## and skips while the folio, its drill tabs or its Take apart button are not
## built; an explode waits out its flight (war_explode_s) before the moment.
## The moment is `war`, taken at frame +90 unless --shot-on says otherwise.
## --war-turn DEG turns the room by a
## REAL right drag (after any --war-zoom); --war-board clicks the easel's
## board (the camera flies to it); --war-board-click fx,fy (implies
## --war-board) then clicks that share of the view — a note there opens the
## full Missive board over the room. --war-cell ID (a sheet id such as
## D4) clicks that cell of the index chart for real — the war marker is
## tossed, then the sheet is laid — and the later steps wait for both.
## A --war-commit PENCILS a draft; --war-deploy MODE then
## clicks the room's resolutions scroll for real: `review` shoots it unrolled,
## `seal` clicks Seal and send and shoots the crown's arms pressing into the
## wax, `sent` waits for the seal to be sent (the news, the riding pennants).
## --war-leave TAB clicks that bottom tab with drafts standing and shoots the
## leave prompt.
var _war_deploy := ""
## --war-via "fx,fy;…" (after --war-drag): Add waypoint on the confirm panel,
## then a real click at each share of the view; --war-bend fx,fy drags the
## middle of the route's last leg there.
var _war_via: Array = []
var _war_bend := Vector2(-1, -1)
var _war_leave := ""
var _war_room := false
## --war-room-at F (with --war-room): the frame the WAR ROOM tab is clicked
## (default 30), so a run with --speed can open the room mid-march. Every run
## prints `war sync`: each regiment's spot by the kernel, where the 3D map
## DRAWS it and where the room's piece stands, all in pack px 
## (the room's pieces stand where the map shows them).
var _war_room_at := 30
var _war_focus := ""
var _war_commit := false
var _war_sheet := -1
var _war_piece := ""
var _war_folio := ""
var _war_task := false   # --war-task: the docked folio's Send task clicked for real
var _war_folio_inner := false   # the held-up book's tab still to click
var _war_drag := Vector2(-1, -1)
var _war_drag_px := Vector2(-1, -1)
var _war_focus_px := Vector2(-1, -1)   # --war-focus-px x,y: lean in on a pack point, not a piece
var _war_hover := Vector2(-1, -1)   # --war-hover fx,fy: rest the pointer there for the slip
var _war_zoom := -1.0
var _war_turn := 0.0
var _war_cell := ""
var _war_cells_more: Array[String] = []
var _war_piece_clicked := false
var _war_board := false
var _war_board_click := Vector2(-1, -1)
var _war_phase := 0
var _war_plan_menu := Vector2(-1, -1)   # --war-plan-menu fx,fy: a REAL right click on open table (the ground menu)
var _war_plan_place := false            # --war-plan-place: then its Place row (the form)
var _war_plan_draw: Array = []   # --war-plan-draw [side:]kind,fx1,fy1,fx2,fy2[;…]: the roll's slot, then a real drag
var _war_spread := 0             # --war-spread N: N land regiments stood side by side near the focus
var _hold_line := 0              # --hold-line N: N regiments stood in the field HOLDING a line facing south, the 3D map looked at them
var _hold_stance := "hold"       # --hold-stance steady: the same stand in the block, not the line
var _war_box := false            # --war-box: the blue crayon, then a real plain drag box round them
var _war_box_hold := false       # --war-box-hold: the same drag, the button kept down (the marquee in the shot)
var _war_supply := false         # --war-supply: a real click on the nearest lit town while the confirm stands
var _war_supply_town := ""        # --war-supply-town CODE|off: choose that town (off: the lit town nearest the laid sheet but off it) through the confirm's select_supply (documented exception to real input)
var _war_supply_list := false    # --war-supply-list: a real click opening the confirm's Supply from list
var _war_edit := false           # --war-edit: the draft pennant's Edit route… after the commit
var _war_hint := false           # --war-hint: a spy report of foreign men seeded near the focus
var _war_plan_select := ""       # --war-plan-select first|hint: the red selection by a real click
var _war_wait := 0               # --war-wait N: N more frames before the moment (the hint's ants walk on)
var _war_plan_hover := false            # --war-plan-hover: rest the pointer on the first supposed piece (the slip)
var _war_plans_demo := false   # --war-plans-demo: a fixed set of plans laid near the first land piece before the room opens
var _war_at := 0
## --shot-on report|flight|board|card|spymenu takes the shot --shot-delay N
## frames (default 6) after that moment rather than at --shot-frame.
var _shot_on := ""
var _shot_delay := 6
var _shot_at := -1
var _play_from := -1
var _play_done := -1
## --also F:path takes an extra shot at frame F (repeatable), so one run's
## world load serves several pictures.
var _also: Dictionary = {}


## The tool's own session, provided on this node for every view under it.
var session: Session

func _ready() -> void:
	session = Session.make_on(self)
	_capture_started_ms = Time.get_ticks_msec()
	FrameCap.forced = 0  # a shot waits frames; the player's cap would only slow it
	var args := OS.get_cmdline_user_args()
	_frozen_options = battle_save_options(args)
	if _frozen_options.has("error"):
		_frozen_fail(String(_frozen_options["error"]))
		return
	_battle_save = String(_frozen_options.get("--battle-save", ""))
	_group_evidence = String(_frozen_options.get("--group-evidence", ""))
	var i := 0
	while i < args.size() - 1:
		if args[i] == "--out":
			_out = args[i + 1]
		elif args[i] == "--battle-case":
			_battle_case = args[i + 1]
		elif args[i] == "--battle-arm":
			_battle_arm = args[i + 1]
		elif args[i] == "--battle-raise":
			_battle_raise = args[i + 1]
		elif args[i] == "--battle-foe":
			_battle_foe = args[i + 1]
		elif args[i] == "--battle-king":
			_battle_king = true
		elif args[i] == "--duel-fate":
			_duel_fate = args[i + 1]
		elif args[i] == "--envoys":
			_envoys = args[i + 1]
		elif args[i] == "--rite":
			_rite = args[i + 1]
		elif args[i] == "--duel-at":
			_duel_at = int(args[i + 1])
		elif args[i] == "--battle-apart":
			_battle_apart = int(args[i + 1])
		elif args[i] == "--battle-skip":
			_battle_skip = int(args[i + 1])
		elif args[i] == "--battle-reinforce":
			_battle_reinforce = int(args[i + 1])
		elif args[i] == "--screen":
			_screen = args[i + 1]
		elif args[i] == "--seed":
			_seed = int(args[i + 1])
		elif args[i] == "--scale":
			_scale = float(args[i + 1])
		elif args[i] == "--layer":
			_layer = args[i + 1]
		elif args[i] == "--laws-page":
			_laws_page = args[i + 1]
		elif args[i] == "--laws-decree":
			_laws_decree = args[i + 1]
		elif args[i] == "--speaker":
			_speaker = args[i + 1]
		elif args[i] == "--event":
			_event = args[i + 1]
		elif args[i] == "--debate":
			_debate = int(args[i + 1])
		elif args[i] == "--tab":
			_tab = int(args[i + 1])
		elif args[i] == "--narration":
			_narration = int(args[i + 1])
		elif args[i] == "--council":
			_council = true
		elif args[i] == "--pose":
			_pose = args[i + 1]
		elif args[i] == "--manor":
			_manor = args[i + 1]
		elif args[i] == "--lang":
			_lang = args[i + 1]
			TranslationServer.set_locale(_lang)   # before a screen says its first words
		elif args[i] == "--realm":
			_realm_page = args[i + 1]
		elif args[i] == "--house":
			_house = args[i + 1]
		elif args[i] == "--house-dues":
			_house_dues = int(args[i + 1])
		elif args[i] == "--person":
			_person = args[i + 1]
		elif args[i] == "--person-press":
			_person_press = args[i + 1].split(",")
		elif args[i] == "--town":
			_town = args[i + 1]
		elif args[i] == "--wall":
			_wall = int(args[i + 1])
		elif args[i] == "--regiment":
			_regiment = args[i + 1]
		elif args[i] == "--hover-icon":
			_hover_icon = int(args[i + 1])
		elif args[i] == "--build":
			_build = args[i + 1]
		elif args[i] == "--idle":
			_idle = args[i + 1]
		elif args[i] == "--box3d":
			_box3d.append(args[i + 1].split(","))
		elif args[i] == "--click3d":
			var parts := args[i + 1].split(",")
			_click3d = Vector2(float(parts[0]), float(parts[1]))
		elif args[i] == "--pal":
			var pv := args[i + 1].split("=")
			if pv.size() == 2:
				_pal[pv[0]] = pv[1]
		elif args[i] == "--war-exec":
			_war_execs.append(args[i + 1])
		elif args[i] == "--set":
			var sv := args[i + 1]
			var colon := sv.rfind(":", sv.find("="))
			var eq := sv.find("=")
			if colon > 0 and eq > colon:
				var raw := sv.substr(eq + 1)
				# a res:// VALUE is a resource (a texture for a sampler uniform)
				_sets.append([sv.substr(0, colon), sv.substr(colon + 1, eq - colon - 1),
					load(raw) if raw.begins_with("res://") else str_to_var(raw)])
			else:
				push_error("--set wants TARGET:PROP=VALUE, got %s" % sv)
		elif args[i] == "--bal":
			var kv := args[i + 1].split("=")
			if kv.size() == 2:
				_bal[kv[0]] = float(kv[1])
		elif args[i] == "--hover3d":
			var hparts := args[i + 1].split(",")
			_hover3d = Vector2(float(hparts[0]), float(hparts[1]))
		elif args[i] == "--weather":
			_weather = args[i + 1]
		elif args[i] == "--hour":
			_hour = float(args[i + 1])
		elif args[i] == "--at3d":
			var aparts := args[i + 1].split(",")
			_at3d = Vector2(float(aparts[0]), float(aparts[1]))
		elif args[i] == "--march3d":
			var mparts := args[i + 1].split(",")
			_march3d = Vector2(float(mparts[0]), float(mparts[1]))
		elif args[i] == "--war-via":
			for pt in args[i + 1].split(";"):
				var wparts := pt.split(",")
				_war_via.append(Vector2(float(wparts[0]), float(wparts[1])))
		elif args[i] == "--war-bend":
			var wb := args[i + 1].split(",")
			_war_bend = Vector2(float(wb[0]), float(wb[1]))
		elif args[i] == "--march-via":
			for pt in args[i + 1].split(";"):
				var vparts := pt.split(",")
				_march_via.append(Vector2(float(vparts[0]), float(vparts[1])))
		elif args[i] == "--march-bend":
			var bparts := args[i + 1].split(",")
			_march_bend = Vector2(float(bparts[0]), float(bparts[1]))
		elif args[i] == "--march-at":
			_march_at = int(args[i + 1])
		elif args[i] == "--shot-frame":
			_shot_frame = int(args[i + 1])
		elif args[i] == "--look3d":
			for part in args[i + 1].split(","):
				_look3d.append(float(part))
		elif args[i] == "--click-courier":
			_click_courier = int(args[i + 1])
		elif args[i] == "--yaw3d":
			_yaw3d = float(args[i + 1])
		elif args[i] == "--zoom3d":
			_zoom3d = float(args[i + 1])
		elif args[i] == "--quality":
			Map3DQuality.forced = args[i + 1]  # before the view's first load, as bench.gd
		elif args[i] == "--supply-front":
			_supply_front = true
		elif args[i] == "--supply-front-reg":
			_supply_front = true
			_supply_front_reg = args[i + 1]
		elif args[i] == "--supply-front-before":
			_supply_front = true
			_supply_front_before = true
		elif args[i] == "--supply-flow":
			var sf := args[i + 1].split(",")
			_supply_flow = Vector2(float(sf[0]), float(sf[1]))
		elif args[i] == "--supply-flow-piece":
			_supply_flow_piece = args[i + 1]
		elif args[i] == "--follow3d":
			for part in args[i + 1].split(","):
				_follow3d.append(float(part))
		elif args[i] == "--speed":
			_speed = int(args[i + 1])
		elif args[i] == "--spy3d":
			for pt in args[i + 1].split(";"):
				var sp := pt.split(",")
				_spy3d.append(Vector2(float(sp[0]), float(sp[1])))
		elif args[i] == "--play-days":
			_play_days = int(args[i + 1])
		elif args[i] == "--missives":
			_missives = args[i + 1]
		elif args[i] == "--ledger":
			_ledger = args[i + 1]
		elif args[i] == "--ledger-open":
			_ledger_open = args[i + 1]
		elif args[i] == "--ledger-search":
			_ledger_search = args[i + 1]
		elif args[i] == "--ledger-menu":
			_ledger_menu = args[i + 1]
		elif args[i] == "--factor-stock":
			_factor_stock = int(args[i + 1])
		elif args[i] == "--ledger-select":
			_ledger_select = args[i + 1]
		elif args[i] == "--war-room-at":
			_war_room_at = int(args[i + 1])
		elif args[i] == "--war-sheet":
			_war_sheet = int(args[i + 1])
		elif args[i] == "--war-piece":
			_war_piece = args[i + 1]
		elif args[i] == "--war-focus-px":
			var fparts := args[i + 1].split(",")
			_war_focus_px = Vector2(float(fparts[0]), float(fparts[1]))
		elif args[i] == "--war-focus":
			_war_focus = args[i + 1]
		elif args[i] == "--war-plan-menu":
			var mp := args[i + 1].split(",")
			_war_plan_menu = Vector2(float(mp[0]), float(mp[1]))
		elif args[i] == "--war-plan-place":
			_war_plan_place = true
		elif args[i] == "--war-plan-draw":
			for one: String in args[i + 1].split(";"):
				_war_plan_draw.append(one.split(","))
		elif args[i] == "--war-spread":
			_war_spread = int(args[i + 1])
		elif args[i] == "--hold-line":
			_hold_line = int(args[i + 1])
		elif args[i] == "--hold-stance":
			_hold_stance = args[i + 1]
		elif args[i] == "--war-plan-select":
			_war_plan_select = args[i + 1]
		elif args[i] == "--war-wait":
			_war_wait = int(args[i + 1])
		elif args[i] == "--war-plan-hover":
			_war_plan_hover = true
		elif args[i] == "--war-plans-demo":
			_war_plans_demo = true
		elif args[i] == "--war-zoom":
			_war_zoom = float(args[i + 1])
		elif args[i] == "--war-deploy":
			_war_deploy = args[i + 1].to_lower()
		elif args[i] == "--war-leave":
			_war_leave = args[i + 1].to_upper()
		elif args[i] == "--war-cell":
			# "D4" or "D4,E4,…": each cell clicked in turn once the last toss has landed
			var cells := args[i + 1].to_upper().split(",")
			_war_cell = cells[0]
			for c in range(1, cells.size()):
				_war_cells_more.append(cells[c])
		elif args[i] == "--war-turn":
			_war_turn = float(args[i + 1])
		elif args[i] == "--war-board-click":
			var bparts := args[i + 1].split(",")
			_war_board_click = Vector2(float(bparts[0]), float(bparts[1]))
		elif args[i] == "--war-task":
			_war_task = true
		elif args[i] == "--war-folio":
			_war_folio = args[i + 1].to_lower()
		elif args[i] == "--war-drag":
			var dparts := args[i + 1].split(",")
			_war_drag = Vector2(float(dparts[0]), float(dparts[1]))
		elif args[i] == "--war-drag-px":
			# the march's end as a pack point (the view's share of it found at the shot)
			var dpx := args[i + 1].split(",")
			_war_drag_px = Vector2(float(dpx[0]), float(dpx[1]))
			_war_drag = Vector2(0.5, 0.5)
		elif args[i] == "--war-supply-town":
			_war_supply_town = args[i + 1]
		elif args[i] == "--war-hover":
			var hparts := args[i + 1].split(",")
			_war_hover = Vector2(float(hparts[0]), float(hparts[1]))
		elif args[i] == "--shot-on":
			_shot_on = args[i + 1]
		elif args[i] == "--shot-delay":
			_shot_delay = int(args[i + 1])
		elif args[i] == "--click-reply":
			var rcf := args[i + 1].split("@")
			_reply_click = int(rcf[0])
			var rfs := rcf[1].split(",") if rcf.size() > 1 else PackedStringArray(["20"])
			_reply_click_frame = int(rfs[0])
			for k in range(1, rfs.size()):
				_reply_click_more.append(int(rfs[k]))
		elif args[i] == "--council-click" or args[i] == "--council-hover":
			var cf := args[i + 1].split("@")
			_council_click = int(cf[0])
			_council_click_frame = int(cf[1]) if cf.size() > 1 else 20
			_council_hover = args[i] == "--council-hover"
		elif args[i] == "--title-click":
			var rf := args[i + 1].split("@")
			_title_click = rf[0]
			_title_click_frame = int(rf[1]) if rf.size() > 1 else 20
		elif args[i] == "--also":
			var fp := args[i + 1].split(":")
			_also[int(fp[0])] = fp[1]
		elif args[i] == "--resolution":
			var wh := args[i + 1].split("x")
			if wh.size() == 2:
				_res = Vector2i(int(wh[0]), int(wh[1]))
		i += 1
	_war_room = args.has("--war-room")
	_war_commit = args.has("--war-commit")
	_war_box = args.has("--war-box") or args.has("--war-box-hold")
	_war_box_hold = args.has("--war-box-hold")
	_war_supply = args.has("--war-supply")
	_war_supply_list = args.has("--war-supply-list")
	_war_edit = args.has("--war-edit")
	_war_hint = args.has("--war-hint")
	_war_board = args.has("--war-board") or _war_board_click.x >= 0.0
	if _war_room and _shot_on == "":
		_shot_on = "war"
	if _war_drag.x >= 0.0 and _war_piece == "" and not _war_box:
		push_warning("--war-drag needs --war-piece or --war-box (a selection to draw the march for)")
	_march_confirm = args.has("--march-confirm")
	_ledger_search_pick = args.has("--ledger-search-pick")
	_march_commit = args.has("--march-commit")
	_trace_couriers = args.has("--trace-couriers")
	_dev = args.has("--dev")
	_pause_menu = args.has("--pause-menu")
	_title = args.has("--title")
	_quiet = args.has("--quiet")
	# --still: the window takes no input at all, so a pointer resting over the
	# shot's window (its own mouse) cannot hover a kingdom, show a
	# town's name or zoom the map; never with a flag that clicks or hovers.
	if args.has("--still"):
		get_tree().root.gui_disable_input = true
	_spy_menu_only = args.has("--spy-menu-only")
	_show_on_map = args.has("--show-on-map")
	if not SCENES.has(_screen):
		push_error("unknown screen %s; choose from %s" % [_screen, SCENES.keys()])
		Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
		get_tree().quit(2)
		return
	if _battle_save != "":
		_frozen_file_hash = FileAccess.get_sha256(_battle_save)
		var raw := SaveLoad.load_game(_battle_save)
		if raw == null:
			_frozen_fail("missing/corrupt save")
			return
		_frozen_raw_hash = SaveLoad.state_hash(raw)
		var loaded: Kernel.Result = session.run(&"load_campaign", [_battle_save])
		if loaded != Kernel.Result.OK:
			_frozen_fail("%s (%s)" % [CampaignMessages.text(session.kernel.data, session.kernel.state, loaded, session.kernel.last_error_detail),
				Words.text(session.kernel.data, session.kernel.state, session.kernel.last_error_detail)])
			return
		_frozen_loaded_hash = SaveLoad.state_hash(session.kernel.state)
		var source_ctx := Map3DContext.new(session.kernel.data, {})
		source_ctx.game.state_fn = func() -> GameState: return session.kernel.state
		var source_check := battle_capture_source(source_ctx)
		if source_check.has("error"):
			_frozen_fail(String(source_check["error"]))
			return
		var world_status := Map3DWorldLoader.status(Map3DView.scene_path_for(session.kernel.data.map_id))
		if world_status.state not in ["ok", "legacy"]:
			_frozen_fail("missing/invalid built world: " + world_status.why)
			return
		var warm_error := battle_capture_warm(BootLoads.TABLES + GameShell.OVERLAY_SCENES)
		if warm_error != "":
			_frozen_fail(warm_error)
			return
	else:
		session.run(&"start_campaign", [_seed])
	# the news bar's lines, so a run shows what the player was told
	session.news_published.connect(func(said: Dictionary) -> void:
		print("news [%s]: %s" % [Words.text(null, null, Calendar.date_of_day(NewsDate.day(session.kernel.state))) if session.kernel.state != null else "", Words.text(session.kernel.data, session.kernel.state, said)]))
	for key: String in _bal:
		session.kernel.data.balance[key] = _bal[key]
	if _duel_fate != "":
		for some in session.kernel.data.duel_fates:
			some.weight = 1 if some.fate == _duel_fate else 0
	for key: String in _pal:
		session.kernel.data.terrain_palette[key] = _pal[key]
	for st: Array in _sets:
		if String(st[0]).begins_with("res://"):
			var r: Resource = load(String(st[0]))
			if r == null:
				push_error("--set: no resource %s" % st[0])
			else:
				r.set(String(st[1]), st[2])
				_held.append(r)
				print("set %s:%s = %s" % [st[0], st[1], r.get(String(st[1]))])
	if _quiet:
		session.fixture(func(s: GameState) -> void: EventState.edit_of(s).scheduled.clear())
		for beat in session.kernel.data.chapter_events:   # one the war brings later waits like an ambient one
			beat.category = "quiet"
		session.kernel.data.balance["event_base_chance"] = 0.0
		session.kernel.data.balance["event_pity_ticks"] = 1000000.0
		# the reign's opening tick, as GameRoot.begin_new_reign runs it —
		# without it the clock starts at tick 0, whose days repeat tick 1's
		session.run(&"next_tick")
	if _supply_flow != Vector2.INF:
		_lay_supply_flow()
	if _supply_front:
		_lay_supply_front()
	if _res != Vector2i.ZERO:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		DisplayServer.window_set_size(_res)
		get_window().size = _res
	else:
		_viewport = SubViewport.new()
		_viewport.size = Vector2i(int(WIDTH * _scale), int(HEIGHT * _scale))
		_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
		add_child(_viewport)
	GameShell.stepwise_overlays = false   # a shot reads every overlay at once
	var packed: PackedScene = load(String(SCENES[_screen]))
	var screen: Control = packed.instantiate()
	# GameRoot applies the theme itself; for a bare screen we stand in for it,
	# or every Button would render in Godot's default grey and the shot would lie.
	if _screen != "root":
		screen.theme = UiPalette.build_theme()
	# The screen lays out inside a holder that IS the design viewport, and the
	# holder is what scales — anchoring the screen straight to the enlarged
	# SubViewport would lay it out in window pixels and stretch nothing.
	if _res != Vector2i.ZERO:
		# Straight into the window: the project's stretch settings do the rest,
		# exactly as they do for a player.
		add_child(screen)
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	else:
		var holder := Control.new()
		holder.size = Vector2(WIDTH, HEIGHT)
		holder.scale = Vector2(_scale, _scale)
		_viewport.add_child(holder)
		holder.add_child(screen)
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if _screen == "root":
		_root = screen as GameRoot
		# A shot is the game as a new player sees it: the player's own DEV MODE
		# setting (settings.cfg, which would lift the fog and show every realm's
		# regiments) is overridden in memory, never written; --dev asks for it.
		# The player's FPS row likewise: no counter in a shot.
		_root.settings().override_unsaved(_dev, false)
		DevMode.on = _dev
		_root.fps_counter().visible = false
	elif screen.has_method("enter_court"):
		screen.call("enter_court", null)
	if screen.has_method("start"):
		_stage_talk(screen)



## The middle of a planned route's last leg, pack px, on the curve it walks
## (MarchRoute) — where --march-bend / --war-bend grab the line.
func _last_leg_middle(pts: Array) -> Vector2:
	var pts_m: Array = []
	for p: Vector2 in pts:
		pts_m.append(MapCoords.pack_to_metres(session.kernel.data, p))
	var last: Array = MarchRoute.legs(pts_m, int(session.kernel.data.bal("army_route_sample_m"))).back()
	if last.size() < 3:
		return (pts[pts.size() - 2] as Vector2).lerp(pts[pts.size() - 1], 0.5)
	@warning_ignore("integer_division")
	return MapCoords.metres_to_pack(session.kernel.data, last[last.size() / 2])


## The frames the --march3d sequence takes before its bend and commit: the
## piece, MARCH, then six a point (move, click, Add waypoint).
func _march_steps() -> int:
	return 4 + 6 * (_march_via.size() + 1)


## One step of the --march3d sequence at offset `o` frames. REAL input all the
## way (a shot that calls the view's and the menu's functions
## directly can hide that a chosen order is thrown away): mouse events pushed into
## the viewport the view lives in, so they route through the GUI exactly as a
## player's clicks do, the menu row chosen in PopupMenu.activate_item's order,
## and the confirm panel's buttons clicked where they stand.
func _march3d_step(o: int) -> void:
	var mv: Map3DView = _root.current_screen.map3d_view()
	var menu := _root.current_screen.get_node("%ArmyOrders") as ArmyOrderMenu
	var points: Array = []
	for v: Vector2 in _march_via:
		points.append(mv.size * v)
	points.append(mv.size * _march3d)
	if o == 0:
		# the first piece whose box is actually inside the view
		var target := Vector2(-1, -1)
		for code: String in mv._hud.armies().unit_rects():
			var c := (mv._hud.armies().unit_rects()[code] as Rect2).get_center()
			if Rect2(Vector2.ZERO, mv.size).has_point(c):
				target = c
				break
		if target.x < 0.0:
			push_error("march3d: no piece on screen")
		else:
			_real_click(mv, target)
			print("march3d: menu open=%s selected=%s" % [menu.visible, mv.selected_army()])
	elif o == 2:
		# MARCH…, hidden first and then id_pressed — PopupMenu.activate_item's order
		menu.hide()
		menu.id_pressed.emit(0)
		print("march3d: aiming=%s" % menu.aiming())
	elif o < _march_steps():
		@warning_ignore("integer_division")
		var k := (o - 4) / 6
		var at: Vector2 = points[k]
		match (o - 4) % 6:
			0:
				_real_move(mv, at)
			2:
				if _march_confirm:
					_real_click(mv, at)
					print("march3d: confirm open=%s pending=%s waypoints=%s" % [menu.shown_confirm() != null,
						menu.pending(), menu.waypoints()])
			4:
				if _march_confirm and k < _march_via.size() and menu.shown_confirm() != null:
					var add := menu.shown_confirm().add_button()
					_real_click(add, add.size * 0.5)
					print("march3d: waypoint added, waypoints=%s" % [menu.waypoints()])
	elif o == _march_steps() and _march_bend.x >= 0.0 and menu.shown_confirm() != null:
		var edit := mv._input.route
		var grab: Variant = edit.screen_of(_last_leg_middle(Map3DRouteEdit.control_points(mv.aim, edit.ctx, mv._ctx.game, mv._units)))
		if grab == null:
			push_error("march3d: the route's middle is off the camera")
		else:
			_real_drag(mv, grab, mv.size * _march_bend)
			print("march3d: bent from %s, waypoints=%s" % [grab, menu.waypoints()])
	elif o == _march_steps() + 2 and _march_commit and menu.shown_confirm() != null:
		var code := menu.aiming()
		var ok := menu.shown_confirm().confirm_button()
		_real_click(ok, ok.size * 0.5)
		print("march3d: order=%s days=%d clock=%d aiming_after=%s couriers=%s" % [
			ArmyRoute.order_of(session.kernel.data, session.kernel.state, code),
			MarchForecast.days_out(session.kernel.data, session.kernel.state, code), session.clock.speed, menu.aiming(),
			session.kernel.state.couriers])


## A left click at `local` (design px of `c`), pushed into c's viewport as
## a player's press and release would arrive.
func _real_click(c: Control, local: Vector2) -> void:
	_real_move(c, local)
	for down in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_LEFT
		e.pressed = down
		e.position = c.get_global_transform_with_canvas() * local
		e.global_position = e.position
		c.get_viewport().push_input(e, true)


func _real_key(c: Control, code: Key, unicode: int) -> void:
	for down in [true, false]:
		var e := InputEventKey.new()
		e.keycode = code
		e.physical_keycode = code
		e.unicode = unicode if down else 0
		e.pressed = down
		c.get_viewport().push_input(e, true)


## A real left DRAG across a control: press at `from`, eight motion events with
## the left button held walking to `to`, release at `to` — all pushed through
## the viewport, like a hand.
func _real_drag(c: Control, from: Vector2, to: Vector2) -> void:
	_real_move(c, from)
	var origin := c.get_global_transform_with_canvas()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.position = origin * from
	press.global_position = press.position
	c.get_viewport().push_input(press, true)
	var last := from
	for i in range(1, 9):
		var at := from.lerp(to, float(i) / 8.0)
		var m := InputEventMouseMotion.new()
		m.button_mask = MOUSE_BUTTON_MASK_LEFT
		m.position = origin * at
		m.global_position = m.position
		m.relative = at - last
		last = at
		c.get_viewport().push_input(m, true)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.position = origin * to
	release.global_position = release.position
	c.get_viewport().push_input(release, true)


## A real RIGHT drag across a control (the WAR ROOM's turn): press, eight
## motions with the right button held, release — pushed through the viewport.
func _real_right_drag(c: Control, from: Vector2, to: Vector2) -> void:
	_real_move(c, from)
	var origin := c.get_global_transform_with_canvas()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_RIGHT
	press.pressed = true
	press.button_mask = MOUSE_BUTTON_MASK_RIGHT
	press.position = origin * from
	press.global_position = press.position
	c.get_viewport().push_input(press, true)
	var last := from
	for i in range(1, 9):
		var at := from.lerp(to, float(i) / 8.0)
		var m := InputEventMouseMotion.new()
		m.button_mask = MOUSE_BUTTON_MASK_RIGHT
		m.position = origin * at
		m.global_position = m.position
		m.relative = at - last
		last = at
		c.get_viewport().push_input(m, true)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_RIGHT
	release.pressed = false
	release.position = origin * to
	release.global_position = release.position
	c.get_viewport().push_input(release, true)


## A real left drag along a PATH (each point a motion, eight between each
## two), Shift held when `shift` — a drawn stroke or a box, like a hand.
func _real_path(c: Control, pts: Array, shift := false, hold := false) -> void:
	_real_move(c, pts[0])
	var origin := c.get_global_transform_with_canvas()
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.button_mask = MOUSE_BUTTON_MASK_LEFT
	press.shift_pressed = shift
	press.position = origin * (pts[0] as Vector2)
	press.global_position = press.position
	c.get_viewport().push_input(press, true)
	var last: Vector2 = pts[0]
	for j in range(1, pts.size()):
		for i in range(1, 9):
			var at := (pts[j - 1] as Vector2).lerp(pts[j], float(i) / 8.0)
			var m := InputEventMouseMotion.new()
			m.button_mask = MOUSE_BUTTON_MASK_LEFT
			m.shift_pressed = shift
			m.position = origin * at
			m.global_position = m.position
			m.relative = at - last
			last = at
			c.get_viewport().push_input(m, true)
	if hold:
		return   # the button still down: the shot shows the drag (a marquee) in flight
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.pressed = false
	release.shift_pressed = shift
	release.position = origin * last
	release.global_position = release.position
	c.get_viewport().push_input(release, true)


## A pointer enters the viewport before it moves in it: the viewport hands a
## motion to the GUI only once it knows the mouse is inside (the window's
## enter notification), so a lone `--war-hover` move needs it announced first.
func _real_move(c: Control, local: Vector2) -> void:
	c.get_viewport().notification(Node.NOTIFICATION_VP_MOUSE_ENTER)
	var m := InputEventMouseMotion.new()
	m.position = c.get_global_transform_with_canvas() * local
	m.global_position = m.position
	m.relative = Vector2(1.0, 0.0)
	c.get_viewport().push_input(m, true)


## The talk the shot asks for (--speaker, --event, --narration), put on the
## conversation screen `screen`; with --screen root, GameRoot switches to that
## screen first (TALK_FRAME), so the shot has the 3D map and the bottom tab
## strip under the sheet. The shot itself waits until every answer stands on the
## sheet; --also F:PATH shoots them as they come.
const TALK_FRAME := 20
## The screen the talk was put on, null before that.
var _talk: ConversationScene = null

func _wants_talk() -> bool:
	return _event != "" or _speaker != "" or _narration > 0 or _debate > 0

func _stage_talk(screen: Node) -> void:
	if not _wants_talk():
		return
	_talk = screen as ConversationScene
	if _council and screen.has_method("enter_council"):
		screen.call("enter_council")
	if _event != "":
		var sys := EventSystem.new(session.kernel.data)
		# the event waits on the table, as its presenter brings it
		session.fixture(func(s: GameState) -> void:
			s.pending_event = null
			sys._fire(_event, s))
		var ev := session.kernel.state.pending_event
		if ev == null:
			push_error("snapshot_screen: no such event, or every choice gated off: " + _event)
			return
		var beats: Array[ConversationBeats.Beat] = [ConversationBeats.OfEvent.of(ev)]
		screen.call("start", beats, TickReport.new())
	elif _debate > 0:
		session.fixture(func(s: GameState) -> void:
			s.pending_event = null
			s.metrics["treasury"] = 10000.0)
		session.run(&"try_execute", [ActionRequest.make("LEVY_RAISE")])
		screen.call("start", ConversationBeats.of_debate(session.kernel.state.debate).slice(_debate - 1), TickReport.new())
	elif _speaker != "":
		# a reign's first day has no month behind it: run one, so the courtier
		# speaks this month's matters and offers its options
		if session.kernel.current_report == null:
			session.run(&"next_tick")
		var beats: Array[ConversationBeats.Beat] = [_minister_beat(_speaker)]
		screen.call("start", beats, session.kernel.current_report)
		if _tab >= 0 and screen.has_method("show_person_card"):
			screen.call("show_person_card", true)
			screen.dossier.select_tab(_tab)
	else:
		var pages := OpeningNarration.beats(session.kernel.data)
		screen.call("start", pages.slice(clampi(_narration, 1, pages.size()) - 1), null)
	if _pose != "" and screen.has_method("pose_figure"):
		screen.call("pose_figure", _pose, false)


## Whether an answer of the talk is still to come: they surface one after another
## (ConversationScene.REPLY_REVEAL_STEP).
func _answers_to_come() -> bool:
	return is_instance_valid(_talk) and _talk.reply_buttons().any(func(b: Button) -> bool: return not ConversationScene.surfaced(b))


## The courtier's own beat of this month's report (their words and the
## options they raise), else one standing stand-in beat.
func _minister_beat(id: String) -> ConversationBeats.OfMinister:
	if session.kernel.current_report != null:
		var speakers: Array[String] = []
		for b in ConversationBeats.build(session.kernel.current_report, session.kernel.state, session.kernel.data):
			if not b is ConversationBeats.OfMinister:
				continue
			if b.portrait_id == id:
				return b
			speakers.append(b.portrait_id)
		var seats: Array[String] = []
		for sug: Dictionary in session.kernel.current_report.suggestions:
			seats.append(String(sug.get("seat", "")))
		print("snapshot: %s has no beat this month; these do: %s; options by seat: %s"
			% [id, ", ".join(speakers), ", ".join(seats)])
	var st := session.kernel.state
	var texts: Array = []
	var sugs: Array = []
	if st != null and st.characters.has(id):
		var pc: Character = st.characters[id]
		# the stand-in raises the courtier's standing options, so the sheet
		# shows its options and their costs even in a quiet month
		var report: TickReport = session.kernel.current_report
		for sug: Dictionary in (report.suggestions if report != null else []):
			if String(st.council.get(String(sug["seat"]), "")) != id or sugs.size() >= 3:
				continue
			sugs.append(sug)
			texts.append(TemplateVoicer.line(session.kernel.data, "pitch_" + String(sug["pitch_key"]),
				pc.traits, report.tick, {"tradeoff": sug["tradeoff"]}))
	return ConversationBeats.OfMinister.of(id,
		texts if not texts.is_empty() else "Your Grace, the accounts are before you.", sugs)


func _process(_delta: float) -> void:
	if _root != null and not _root.overlays_are_ready():
		return
	_frames += 1
	if _battle_case in ["siege_eve", "crown_siege"] and _frames == 3 and _root != null:
		_stage_crown_siege()
	if _battle_case in ["encounter", "field", "militia", "militia_fight"] and _frames == 20 and _root != null:
		_stage_battle_encounter()
	if _frames == _battle_reinforce and _battle_own != "":
		BattleStage.reinforce(session, _battle_own, _battle_arm)
	if _battle_frame and _root.current_screen.has_method("map3d_view") and _root.current_screen.map3d_view()._ctx != null:
		_battle_frame = false  # the world is loaded: frame the staged battle
		frame_camera(_root.current_screen.map3d_view())
		print("battle framed at frame %d: %s" % [_frames, _at3d])
	if _battle_case == "field" and _frames >= 24 and String(session.kernel.query(&"pending_decision").get("kind", "")) == "encounter":
		session.run(&"resolve_battle_decision", [String(session.kernel.query(&"pending_decision")["token"]), "continue"])
		if _battle_arm != "" and _speed >= 0:
			_start_clock()  # the encounter stopped the clock: play the battle on
	if _envoys_read >= 0 and _frames >= _envoys_read:
		_envoys_read = -1
		_click_parley("GoOn")
	if (_duel_fate != "" or _envoys != "" or _rite != "") and _frames >= _duel_at and _root != null \
			and String(session.kernel.query(&"pending_decision").get("kind", "")) == BattleParley.KIND:
		var step := String(session.kernel.query(&"pending_decision")["step"])
		if step == BattleEnvoys.STEP:
			_answer_envoys()
		elif _rite != "":
			_answer_rite(step)
		elif _duel_fate != "" and not _duel_sent and _click_parley("champion_*"):
			_duel_sent = true
	if _root != null and _pause_menu and _frames == 20:
		_root.toggle_pause_menu()
	if _root != null and _frames == _title_click_frame and _root.current_screen is MainMenu \
			and (_root.current_screen as MainMenu).realm_pending():
		_title_click_frame += 1   # the living map is still opening (BootLoads, a step a frame)
	elif _root != null and _frames == _title_click_frame and _root.current_screen is MainMenu:
		var row := (_root.current_screen as MainMenu).row(_title_click) as Control
		if row == null:
			push_error("--title-click: no title row %s" % _title_click)
		else:
			_real_click(row, row.size * 0.5)
	if _root != null and _frames == _reply_click_frame and _root.current_screen is ConversationScene:
		var replies: Array = (_root.current_screen as ConversationScene).reply_buttons()
		var shown: Array = replies.filter(func(b: Variant) -> bool: return (b as Control).is_visible_in_tree() and ConversationScene.surfaced(b))
		if _reply_click >= shown.size():
			push_error("--click-reply: no option %d (%d shown)" % [_reply_click, shown.size()])
		else:
			var rb: Control = shown[_reply_click]
			_real_click(rb, rb.size * 0.5)
		if not _reply_click_more.is_empty():
			_reply_click_frame = _reply_click_more.pop_front()
	if _root != null and _frames == _council_click_frame and _root.current_screen != null \
			and _root.current_screen.has_method("council_handle"):
		var seal := _root.current_screen.council_handle() as WaxSeal
		if seal == null or _council_click >= seal.mini_centres().size():
			push_error("--council-click: no councillor %d by the seal" % _council_click)
		elif _council_hover:
			_real_move(seal, seal.mini_centres()[_council_click])
		else:
			_real_click(seal, seal.mini_centres()[_council_click])
	if _hour >= 0.0:
		Map3DDaylight.hold(_hour)
	# GameRoot boots into the menu; step it into the court so the shot shows
	# the gameplay chrome (top bar, bottom tabs, ticker) around a real screen.
	if _lang != "" and _frames == 4:   # after the game's settings have set theirs
		TranslationServer.set_locale(_lang)
	if _root != null and _frames == 4 and not _title:
		_root._switch_to(GameShell.State.COURT)
		_root.current_screen.enter_court(null)
		if _layer != "":
			if _layer.to_upper() == "LAWS" and _laws_decree != "":
				var at := _laws_decree.split("@")
				var lv := at[0].split("=")
				session.run(&"try_execute", [ActionRequest.make("LAW_SET", {"law": lv[0], "value": lv[1]})])
				for d in (int(at[1]) if at.size() > 1 else 0):
					session.run(&"advance_day")
			_root._on_bottom_tab(_layer.to_upper())
			if _layer.to_upper() == "LAWS" and _laws_page != "":
				_root._laws_screen.show_page(_laws_page)
		if _manor != "" and _root.current_screen.has_method("detail_panel"):
			var cell := MapManors.find(session.kernel.data, _manor) if _manor != "first" else int(MapManors.manors_of_house(
				session.kernel.data, session.kernel.state, MapManors.crown(session.kernel.state), session.kernel.data.resolve_realm("player_realm"))[0])
			if _idle != "" and cell >= 0 and session.fixture(func(st: GameState) -> Variant: return ManorBuildings.build(session.kernel.data, st, cell, _idle, "snapshot: an idle building")):
				session.fixture(func(s: GameState) -> void: s.idle_buildings[str(cell)] = [_idle])
			if cell < 0:
				push_error("no such manor: " + _manor)
			else:
				if _build != "":
					session.fixture(func(s: GameState) -> void: s.metrics["treasury"] += 1000.0)
					session.run(&"try_execute", [ActionRequest.make("MANOR_BUILD", {"manor": cell, "building": _build})])
					session.fixture(func(s: GameState) -> void: s.day = mini(session.kernel.state.day + 5, Calendar.DAYS_PER_TICK))
				_root.current_screen.map3d_view().look_at_pack(
					MapTerrain.cell_center(session.kernel.data, session.kernel.data.cells[cell]))
				_root.current_screen.map3d_view().select_object(MapTarget.manor(cell))
				_root.current_screen.detail_panel().show_manor(cell)
		if _realm_page != "" and _root.current_screen is CourtScreen:
			_root.current_screen.detail_panel().show_target(MapTarget.realm(session.kernel.data.resolve_realm(_realm_page)))
		if _house != "" and _root.current_screen.has_method("detail_panel"):
			if _house_dues > 0:
				session.fixture(func(s: GameState) -> void:
					HouseContract.remember(session.kernel.data, s, _house, int(session.kernel.data.bal("house_memory_press")),
						Msg.make("house.reason.pressed", {"gold": _house_dues}))
					HouseContract.remember(session.kernel.data, s, _house, int(session.kernel.data.bal("house_memory_undefended")),
						Msg.make("house.reason.undefended"))
					var kept := HouseContract.Month.new()
					kept.withheld = _house_dues
					HouseContract.settle_month(session.kernel.data, s, {_house: kept})
					MissiveLog.add(session.kernel.data, s, MonthLetters.dues_withheld(session.kernel.data, s, [_house])))
			_root.current_screen.detail_panel().show_target(MapTarget.house(_house))
		if _person != "":
			_root.battles.open_character_record(_person)
			for order in _person_press:
				(_root.battles.dossier.get_node(PersonOrders.BUTTONS[order]) as Button).pressed.emit()
		# A march is given on a PAUSED clock: with --march3d
		# the clock starts only once the order is in, as the player's play would.
		if _speed >= 0 and _march3d.x < 0.0 and _spy3d.is_empty():
			_start_clock()
	if _root != null and _frames == _march_at + _march_steps() + 4 and _speed >= 0 and _march3d.x >= 0.0 and _spy3d.is_empty():
		_start_clock()
	if _root != null and not _spy3d.is_empty():
		_spy_step()
	if _root != null:
		_missive_step()
	if _root != null and _ledger != "":
		_ledger_step()
	if _root != null and _war_room:
		_war_room_step()
	if _root != null and not _look3d.is_empty() and _look3d.size() % 4 == 0 \
			and _root.current_screen != null and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		for j in range(0, _look3d.size(), 4):
			if _frames == int(_look3d[j + 3]):
				_root.current_screen.map3d_view().look_at_pack(Vector2(_look3d[j], _look3d[j + 1]), _look3d[j + 2])
	if _root != null and _follow3d.size() == 2 and _frames >= int(_follow3d[1]) and _supply_flow_code != "" \
			and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		var shown: Dictionary = _root.current_screen.map3d_view().unit_pack_positions()
		if shown.has(_supply_flow_code):
			_root.current_screen.map3d_view().look_at_pack(shown[_supply_flow_code], _follow3d[0])
		if _frames % 40 == 0:
			print("follow3d f%d: %s" % [_frames, shown.get(_supply_flow_code, "not shown (%d)" % shown.size())])
	if _root != null and _frames == _click_courier \
			and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		var cv: Map3DView = _root.current_screen.map3d_view()
		var hit := Vector2(-1, -1)
		for id in cv._couriers.screen_rects():
			var cc := (cv._couriers.screen_rects()[id] as Map3DCourierBox).rect.get_center()
			if Rect2(Vector2.ZERO, cv.size).has_point(cc):
				hit = cc
				break
		if hit.x < 0.0:
			push_error("click-courier: no courier on screen (%d couriers)" % session.kernel.state.couriers.size())
		else:
			_real_click(cv, hit)
			var title := _root.current_screen.detail_panel().find_child("Title", true, false) as Label
			print("click-courier: at=%s picked=%s card=%s" % [hit, cv.pick_at(hit),
				title.text if title != null else "?"])
	if _root != null and _frames == 6 and _hold_line > 0 and session.kernel.state != null:
		_seed_hold_line()
	if _root != null and _frames == 8 and _zoom3d > 0.0 \
			and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		var v3: Map3DView = _root.current_screen.map3d_view()
		for st: Array in _sets:
			if not String(st[0]).begins_with("res://"):
				var node := v3.find_child(String(st[0]), true, false)
				if node == null:
					push_error("--set: no node %s in the 3D view" % st[0])
				else:
					node.set(String(st[1]), st[2])
					print("set %s:%s = %s" % [st[0], st[1], node.get(String(st[1]))])
		if _dev:
			v3.set_dev_mode(true)
		if _weather != "":
			v3._weather.set_override(_weather)
		frame_camera(v3)
	if _root != null and _frames == 10 and _click3d.x >= 0.0 \
			and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		var v: Map3DView = _root.current_screen.map3d_view()
		v._selection.select_at(v.size * _click3d)
		print("click3d: ", v._selection.target)
	if _root != null and _frames >= 14 and (_frames - 14) % 4 == 0 and (_frames - 14) / 4 < _box3d.size() \
			and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		var bv: Map3DView = _root.current_screen.map3d_view()
		var spec: PackedStringArray = _box3d[(_frames - 14) / 4]
		var a := bv.size * Vector2(float(spec[0]), float(spec[1]))
		var b := bv.size * Vector2(float(spec[2]), float(spec[3]))
		_real_move(bv, a)
		_real_path(bv, [a, b], spec.has("shift"), spec.has("hold"))
		print("box3d: %s -> %s shift=%s hold=%s selected=%s" % [a, b, spec.has("shift"), spec.has("hold"),
			bv.selected_armies()])
	if _root != null and _frames == 12 and _hover3d.x >= 0.0 \
			and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		var hv: Map3DView = _root.current_screen.map3d_view()
		var at := hv.size * _hover3d
		hv._picker.hover_pick(hv.pick_at(at), at)
		print("hover3d: kingdom=%s name=%s" % [hv._picker.hovered_kingdom(), hv._picker.hover_tooltip()])
	if _root != null and _march3d.x >= 0.0 and _frames >= _march_at and (_frames - _march_at) % 2 == 0 \
			and _frames - _march_at <= _march_steps() + 2 \
			and _root.current_screen.has_method("map3d_view") \
			and _root.current_screen.map3d_view() != null:
		_march3d_step(_frames - _march_at)
	if _root != null and _frames == 6 and _town != "" and _root.current_screen.has_method("detail_panel"):
		var burg: Burg = session.kernel.data.burgs.get(_town)
		if burg == null:
			push_error("no such town: " + _town)
		else:
			if _wall >= 0:
				session.fixture(func(s: GameState) -> void:
					TownWalls.begin(session.kernel.data, s, _town)
					for day in mini(_wall, s.town_walls[_town].days):
						TownWall.edit_of(s, _town).work(s.absolute_day()))
			var v3: Map3DView = _root.current_screen.map3d_view()
			if v3 != null:
				v3.look_at_pack(burg.at)
				v3.select_object(MapTarget.burg(_town))
			_root.current_screen.detail_panel().show_target(MapTarget.burg(_town))
	if _root != null and _frames == 6 and _regiment != "" and _root.current_screen.has_method("detail_panel"):
		var code := _regiment
		if code == "first":
			for r: Unit in Units.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
				if not r.is_naval:
					code = r.regiment_code
					break
		# select:N — the first N land units selected (FORM ARMY offered); army:N — formed too
		var codes: Array = [code]
		if code.begins_with("select:") or code.begins_with("army:"):
			codes = []
			for c: String in session.kernel.state.regiments.keys():
				if ArmyGroups.eligible(session.kernel.data, session.kernel.state, c) and codes.size() < int(code.get_slice(":", 1)):
					codes.append(c)
			if code.begins_with("army:"):
				session.run(&"form_army_group", [codes])
			code = String(codes[0])
		_root.current_screen.detail_panel().show_target(MapTarget.regiment(code, codes))
	if _root != null and _hover_icon >= 0 and _frames == 40 and _root.current_screen.has_method("detail_panel"):
		var found: Array[Control] = []
		_tooltipped(_root.current_screen.detail_panel(), found)
		if _hover_icon < found.size():
			_hover_target = found[_hover_icon]
			print("hover-icon: %s \"%s\"" % [_hover_target.get_class(), _hover_target.tooltip_text])
		else:
			push_error("hover-icon: only %d controls with a tooltip" % found.size())
	if _hover_target != null and _frames > 40:
		var ev := InputEventMouseMotion.new()
		ev.position = get_viewport().get_final_transform() * (_hover_target.get_global_rect().get_center()
			+ Vector2(float(_frames % 2), 0.0))
		ev.global_position = ev.position
		get_viewport().push_input(ev)
	if _trace_couriers and _root != null:
		_trace_courier_frame()
	if _root != null and _frames == TALK_FRAME and _wants_talk():
		_root._switch_to(GameShell.State.CONVERSATION)
		_stage_talk(_root.current_screen)
	if _title and _shot_on == "" and _frames == _shot_frame and _title_click == "" and _root != null \
			and _root.current_screen is MainMenu and (_root.current_screen as MainMenu).realm_pending():
		_shot_frame += 1   # the title is still coming in (the black, the map, the entrance)
	if _frames == _shot_frame and _answers_to_come():
		_shot_frame += 1
	if _also.has(_frames):
		_print_phases()
		_save_shot(String(_also[_frames]))
	if (_shot_on == "" and _frames == _shot_frame) or (_shot_at >= 0 and _frames == _shot_at):
		if session.kernel.state != null:
			print("state at shot: day=%d clock=%d pending_event=%s couriers=%d" % [session.kernel.state.absolute_day(),
				session.clock.speed, session.kernel.state.pending_event != null, session.kernel.state.couriers.size()])
			_print_phases()
			if _supply_front and _root != null and _root.current_screen != null and _root.current_screen.has_method("map3d_view"):
				var mv: Map3DView = _root.current_screen.map3d_view()
				for c: String in SupplyLines.drawn_broken(session.kernel.state):
					var rt := SupplyRoad.route_px(session.kernel.data, session.kernel.state, c)
					if rt.size() >= 2:
						print("supply-front drawn broken: %s town %s at %s, column %s at %s" % [c, rt[0],
							mv.screen_pos_of_px(rt[0]), rt[rt.size() - 1], mv.screen_pos_of_px(rt[rt.size() - 1])])
		if _battle_save != "":
			_frozen_capture()
			return
		var err := _save_shot(_out)
		var how := ("%dx%d window" % [_res.x, _res.y]) if _res != Vector2i.ZERO else ("x%.1f" % _scale)
		print("snapshot %s -> %s (%s, %s, filter %d)" % [
			"ok" if err == OK else "FAILED %d" % err, _out, _screen, how,
			int(ProjectSettings.get_setting("rendering/textures/canvas_textures/default_texture_filter", 0))])
		Map3DWorldCache.clear()  # the kept world leaks at exit otherwise
		get_tree().quit()


## --supply-flow: a marching regiment fed by a FLOWING line from the capital.
func _lay_supply_flow() -> void:
	var repo := session.kernel.data
	var realm := repo.resolve_realm("player_realm")
	var cap := repo.kingdoms[realm].capital_burg
	for r: Unit in Units.regiments_of(repo, realm):
		var code := r.regiment_code
		if r.is_naval or not session.kernel.state.regiments.has(code):
			continue
		if _supply_flow_piece != "" and Units.piece_of(repo, r) != _supply_flow_piece:
			continue
		var at := Units.position_of(repo, session.kernel.state, r)
		session.fixture(func(st: GameState) -> void: ArmyRoute.set_march(repo, st, code, at + _supply_flow))
		_supply_flow_code = code
		var rec := SupplyLines.new_record(cap, 1000, 1)
		rec.state = SupplyLines.FLOWING
		session.fixture(func(s: GameState) -> void: s.supply_lines[code] = rec)
		print("supply-flow: %s at %s marching to %s, fed from %s" % [code, at, at + _supply_flow, cap])
		return


## --supply-front: a FLOWING line from a realm town ahead of the first land
## regiment that has one, then the kernel's own day step (which breaks it).
func _lay_supply_front() -> void:
	var repo := session.kernel.data
	var rear := KingSystem.rear(repo, session.kernel.state)
	var towns: Array = TownStores.realm_towns(repo, session.kernel.state)
	towns.sort()
	for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), session.kernel.state):
		var code := r.regiment_code
		if r.is_naval or not session.kernel.state.regiments.has(code) \
				or (_supply_front_reg != "" and code != _supply_front_reg):
			continue
		var at := Units.position_of(repo, session.kernel.state, r)
		for t: String in towns:
			var b := repo.burgs[t]
			if SupplyLines.is_ahead(repo, rear, at, b.at):
				var rec := SupplyLines.new_record(t, 1000, 1)
				rec.state = SupplyLines.FLOWING
				session.fixture(func(s: GameState) -> void: s.supply_lines[code] = rec)
				var ev: Array = [] if _supply_front_before else SupplyLines.day_step(repo, session.kernel.state)
				print("supply-front: %s at %s fed from %s at %s -> %s; news %s" % [code, at, t, b.at,
					SupplyLines.state_of(session.kernel.state, code), SupplyLines.news(repo, session.kernel.state, ev)])
				return
	print("supply-front: no land regiment has a realm town ahead of it (%d towns); codes %s" % [towns.size(),
		session.kernel.state.regiments.keys().filter(func(c: String) -> bool: return _supply_front_reg == "" or c.begins_with(_supply_front_reg.left(12)))])


## One --trace-couriers line: the frame, day, share, and every courier's
## kernel and drawn spot against his regiment's drawn spot (world XZ metres).
func _trace_courier_frame() -> void:
	if session.kernel.state == null or not _root.current_screen.has_method("map3d_view") \
			or _root.current_screen.map3d_view() == null:
		return
	var v: Map3DView = _root.current_screen.map3d_view()
	var units := v._units.drawn_positions()
	var drawn := v._couriers.shown_positions()
	if session.kernel.state.couriers.is_empty() and session.clock.speed == 0:
		return
	var line := "trace f=%d day=%d bar=\"%s\" share=%.3f clock=%d" % [_frames, session.kernel.state.absolute_day(),
		_bar_date(), session.clock.day_progress, session.clock.speed]
	for c in session.kernel.state.couriers:
		var id := c.id
		var at: Vector2 = drawn.get(id, Vector2(-1, -1))
		var has_reg := units.has(c.target)
		var reg: Vector2 = units.get(c.target, Vector2.ZERO)
		line += " | courier %d rode=%d engine=(%d,%d) legs=%d drawn=(%.0f,%.0f) to_column=%.0f" % [
			id, c.days, c.x_m, c.y_m, c.path.size(),
			at.x, at.y, at.distance_to(reg) if has_reg and drawn.has(id) else -1.0]
	for code: String in units:
		var e: Regiment = session.kernel.state.regiments.get(code)
		var targeted := session.kernel.state.couriers.any(func(c: Courier) -> bool: return c.target == code)
		var order := e.order if e != null else ""
		if order == ArmySystem.ORDER_MARCH or targeted:
			var p: Vector2 = units[code]
			var stands := e.at() if e != null else Vector2i(-1, -1)
			line += " | %s %s engine=(%d,%d) drawn=(%.0f,%.0f) days_left=%d" % [code, order,
				stands.x, stands.y, p.x, p.y,
				MarchForecast.days_to_arrival(session.kernel.data, session.kernel.state, code)]
	print(line)


## The top bar's date as it is drawn: its dial's day, then its DateLabel.
func _bar_date() -> String:
	var dial := _root.find_child("DateDial", true, false)
	var label := _root.find_child("DateLabel", true, false) as Label
	return "%s %s" % [str(dial.get("day")) if dial != null else "?", label.text if label != null else ""]


func _save_shot(path: String) -> int:
	var img := (get_viewport() if _viewport == null else _viewport).get_texture().get_image()
	var abs_path := ProjectSettings.globalize_path(path)
	DirAccess.make_dir_recursive_absolute(abs_path.get_base_dir())
	var err := img.save_png(abs_path)
	print("shot %s at frame %d -> %s" % ["ok" if err == OK else "FAILED", _frames, path])
	return err


## Marks the moment a --shot-on names; the shot follows --shot-delay frames later.
func _moment(what: String) -> void:
	if _shot_on == what and _shot_at < 0:
		_shot_at = _frames + _shot_delay
		print("moment %s at frame %d (day %d)" % [what, _frames, session.kernel.state.absolute_day()])


## Each battle unit's phase (BattlePresentation.unit_phase), printed with a shot.
func _print_phases() -> void:
	for battle: Battle in session.kernel.state.battles if session.kernel.state != null else []:
		print("day %d battle %d rounds=%d phases=%s" % [session.kernel.state.absolute_day(), battle.id, battle.rounds,
			(battle.att.units + battle.def.units).map(func(c: String) -> String: return c + ":" + BattlePresentation.unit_phase(session.kernel.data, session.kernel.state, battle, c))])
		var units: Map3DLayerUnits = _root.current_screen.map3d_view()._units \
			if _root != null and _root.current_screen != null and _root.current_screen.has_method("map3d_view") else null
		if units == null:
			continue
		_print_lines(battle, units)


## Each drawn unit's stands along the battle's axis (world metres from the battle's place, toward
## the attackers) and the clear ground between the two sides' nearest ranks, in metres and in the
## tallest figure's heights: the stand-off's room as the player sees it.
func _print_lines(battle: Battle, units: Map3DLayerUnits) -> void:
	if not battle.ground.deployment_axis_deg >= 0 or battle.spot == null:
		return
	var place := units.ctx.to_world(MapCoords.metres_to_pack(session.kernel.data, battle.at()))
	var axis := MapCoords.facing_vector(int(battle.ground.deployment_axis_deg))
	var near := {"att": INF, "def": -INF}
	var h := 0.0
	for side: String in ["att", "def"]:
		for code: String in battle.side(side).units:
			var piece: Map3DPiece = units._build.pieces.get(code)
			var lo := INF
			var hi := -INF
			var across := Vector2(INF, -INF)
			var groups: Array[Map3DPiece.Group] = []
			if piece != null and piece.in_battle():
				groups = piece.battle.groups
			for group: Map3DPiece.Group in groups:
				var at := (Map3DBattleGroups.stand_xz(units.ctx, piece, group) - place).dot(axis)
				var side_at := (Map3DBattleGroups.stand_xz(units.ctx, piece, group) - place).dot(axis.orthogonal())
				across = Vector2(minf(across.x, side_at), maxf(across.y, side_at))
				lo = minf(lo, at)
				hi = maxf(hi, at)
				var child := group.figure
				h = maxf(h, child.build.height_m * child.build.node.global_basis.get_scale().y)
			if lo == INF:
				continue
			var wide := across.y - across.x
			if side == "att":
				near["att"] = minf(near["att"], lo)
			else:
				near["def"] = maxf(near["def"], hi)
			var rider := Map3DCommanderRider.of_piece(piece)
			print("  line %s (%s) stands %.1f..%.1f m along the axis, %.1f m wide; commander %s" % [code, side, lo, hi, wide,
				"none" if rider == null else "at %.1f along, %.1f across%s" % [
				(Vector2(rider.global_position.x, rider.global_position.z) - place).dot(axis),
				(Vector2(rider.global_position.x, rider.global_position.z) - place).dot(axis.orthogonal()), " (riding)" if rider.riding() else ""]])
	if near["att"] != INF and near["def"] != -INF and h > 0.0:
		print("  between the lines: %.1f m = %.2f figure heights (h %.1f m)" % [near["att"] - near["def"], (near["att"] - near["def"]) / h, h])


func _start_clock() -> void:
	session.clock.set_speed(_speed)
	if _play_from < 0:
		_play_from = session.kernel.state.absolute_day()


## --spy3d: one point every 4 frames from frame 26 (look, right click, choose).
func _spy_step() -> void:
	var cs: Node = _root.current_screen
	if not cs.has_method("map3d_view") or cs.map3d_view() == null:
		return
	var mv: Map3DView = cs.map3d_view()
	var menu := cs.get_node("%SpyOrders") as SpyOrderMenu
	var k := _frames - 26
	if k < 0:
		return
	@warning_ignore("integer_division")
	var n := k / 4
	if n >= _spy3d.size():
		if k == _spy3d.size() * 4 and _speed >= 0 and not _spy_menu_only:
			_start_clock()
		return
	if _spy_menu_only and n > 0:
		return
	var at := mv.size * 0.5
	match k % 4:
		0:
			mv.look_at_pack(_spy3d[n], 6000.0)
		2:
			_real_move(mv, at)
			for down in [true, false]:
				var e := InputEventMouseButton.new()
				e.button_index = MOUSE_BUTTON_RIGHT
				e.pressed = down
				e.position = mv.get_global_transform_with_canvas() * at
				e.global_position = e.position
				mv.get_viewport().push_input(e, true)
			print("spy3d: menu open=%s row=%s where=%s" % [menu.visible,
				menu.get_item_text(0) if menu.item_count > 0 else "-",
				menu.get_item_tooltip(0) if menu.item_count > 0 else "-"])
			if menu.visible:
				_moment("spymenu")
		3:
			if _spy_menu_only:
				return
			menu.hide()
			menu.id_pressed.emit(SpyOrderMenu.SEND)
			var riding := session.kernel.state.couriers
			print("spy3d: sent kind=%s couriers=%d treasury=%d" % ["-" if riding.is_empty() else riding[-1].kind,
				session.kernel.state.couriers.size(), int(session.kernel.state.metrics.get("treasury", 0))])


## --ledger LENS [--ledger-open CODE] [--ledger-select ID] [--ledger-search TEXT
## [--ledger-search-pick]]:
## the LEDGER through its own controls, then the moment `ledger`.
func _ledger_step() -> void:
	var start := 30
	var screen := _root.ledger_screen()
	if _frames == start:
		if _factor_stock > 0:
			session.fixture(func(s: GameState) -> void: s.factor_stock["civil"] = _factor_stock)
		var tab := _root.bottom_bar().button("LEDGER")
		_real_click(tab, tab.size * 0.5)
		print("ledger: open=%s" % screen.visible)
	elif _frames == start + 6:
		var chip := screen.find_child("Lens_" + _ledger, true, false) as Button
		if chip == null:
			push_error("ledger: no lens chip Lens_" + _ledger)
			return
		_real_click(chip, chip.size * 0.5)
		print("ledger: lens=%s cluster=%s stars=%d links=%d" % [screen.lens(), screen.view().cluster(),
			screen.picture().stars.size(), screen.picture().links.size()])
	elif _frames == start + 10 and _ledger_open != "":
		screen.view().drill_requested.emit("province:" + _ledger_open)
		print("ledger: opened %s -> stars=%d" % [_ledger_open, screen.picture().stars.size()])
	elif _frames == start + 14 and _ledger_select != "":
		screen.view().drill_requested.emit(_ledger_select)
		print("ledger: selected %s" % screen.view().selected())
	elif _frames == start + 20:
		screen.view().settle_now()
	elif _frames == start + 24 and _ledger_search != "":
		var box := screen.search_box()
		_real_click(box, box.size * 0.5)
		for ch in _ledger_search:
			_real_key(box, OS.find_keycode_from_string(ch.to_upper()) if ch != " " else KEY_SPACE, ch.unicode_at(0))
	elif _frames == start + 26 and _ledger_search != "":
		print("ledger: search '%s' -> %s" % [screen.search_box().text, screen.search_matches().map(
			func(e: Dictionary) -> String: return "%s (%s)" % [e["label"], e["kind"]])])
	elif _frames == start + 28 and _ledger_search_pick:
		_real_key(screen.search_box(), KEY_ENTER, 0)
		print("ledger: picked %s, opened %s" % [screen.view().selected(), screen.opened().keys()])
	elif _frames == start + 32 and _ledger_search_pick:
		screen.view().settle_now()
	elif _frames == start + 32 and _ledger_menu != "":
		screen.get_viewport().gui_embed_subwindows = true   # a menu is a window of its own, which no shot holds
	elif _frames == start + 36 and _ledger_menu != "":
		screen.view().orders_requested.emit(_ledger_menu, screen.view().size * 0.5)
		var menu := screen.find_child("Orders", true, false) as PopupMenu
		print("ledger: orders of %s: %d, shown=%s at %s" % [_ledger_menu, menu.item_count, menu.visible, menu.position])
	elif _frames == start + 40:
		_moment("ledger")


## --war-plans-demo:
## the staff's marks and two supposed pieces laid through the session near the
## --war-focus regiment (else the first land piece), offsets in km — a fixed
## scene for the plan layer's look.
func _seed_war_plans() -> void:
	var at := Vector2(-1, -1)
	for q: Dictionary in WarRoom.pieces(session.kernel.data, session.kernel.state):
		if not bool(q["naval"]) and (_war_focus == "" or String(q["code"]) == _war_focus):
			at = q["at"]
			break
	var k := 1000.0 / float(MapCoords.metres_per_pack_px(session.kernel.data))
	var km := func(x: float, y: float) -> Vector2: return at + Vector2(x, y) * k
	var side := String(WarGround.sides(session.kernel.data, session.kernel.state)[0])
	print("war plans: ", [
		session.run(&"draw_plan", ["front", "blue", PackedVector2Array([km.call(14, -14), km.call(15, -4), km.call(16, 4), km.call(17, 10)]), 0.0, "", false, 1]),
		session.run(&"draw_plan", ["front", "red", PackedVector2Array([km.call(24, -14), km.call(25, -6), km.call(27, 2), km.call(30, 8)]), 0.0, "", false, 0]),
		session.run(&"draw_plan", ["phase", "blue", PackedVector2Array([km.call(8, -16), km.call(9, 0), km.call(8, 14)]), 0.0, "Line I", false]),
		session.run(&"draw_plan", ["objective", "red", PackedVector2Array([km.call(26, -3)]), 3.0 * k, "Obj. A", false]),
		session.run(&"place_plan_piece", ["cavalry", 2000, side, km.call(29, -1), 180]),
		session.run(&"place_plan_piece", ["infantry", 3000, WarPlans.UNKNOWN, km.call(30, 6), 180])])


## --war-room [--war-sheet N] [--war-zoom M] [--war-piece CODE [--war-drag fx,fy]]
## [--war-folio full|DRILL|arm:ARM|explode]: the WAR ROOM through its own tab and its own
## gestures, then the moment `war`. Each step waits for the one before it by
## CONDITION, never by a fixed frame: the tab opened and a sheet laid, the
## requested sheet laid and the roll over (then a few frames for its ink), the
## camera leant, the piece clicked or raked (its screen place read AFTER the
## camera and the sheet are settled), then the folio, then the shot.
func _war_room_step() -> void:
	var screen := _root.war_room_screen()
	var view := screen.view()
	if _war_phase == 0:
		if _frames == _war_room_at:
			_war_sync("map")
			if _war_plans_demo:
				_seed_war_plans()
			if _war_spread > 0:
				_seed_war_spread()
			if _war_hint:
				_seed_war_hint()
			var tab := _root.bottom_bar().button("WAR ROOM")
			_real_click(tab, tab.size * 0.5)
			print("war: open=%s sheet=%d" % [screen.visible, view.sheet_index()])
			print("war: pieces=%s" % [WarRoom.pieces(session.kernel.data, session.kernel.state).map(func(q: Dictionary) -> String:
				return "%s@%d" % [q["code"], int(q["sheet"])])])
			_war_to(1)
	elif _war_phase == 1:
		# the room is open and a sheet is laid and not rolling: ask for the other
		if screen.visible and view.sheet_index() >= 0 and not view.rolling():
			for path: String in _war_execs:
				(load(path) as GDScript).new().apply(view)
				print("war exec %s" % path)
			for st: Array in _sets:   # --set NODE:PROP=VALUE on a node of the room's screen
				var node := screen.find_child(String(st[0]), true, false) if not String(st[0]).begins_with("res://") else null
				if node != null:
					node.set(String(st[1]), st[2])
					print("set %s:%s = %s" % [st[0], st[1], node.get(String(st[1]))])
			if _war_cell != "":
				_war_chart_click(view, _war_cell)
				_war_sheet = -1   # a toss may lay a union: wait on the toss and the roll, not a lead cell
			elif _war_sheet >= 0 and view.sheet_index() != _war_sheet:
				view.swap_to(_war_sheet)
				print("war: swapping to sheet %d" % _war_sheet)
			_war_to(2)
	elif _war_phase == 2:
		if not _war_cells_more.is_empty():
			# --war-cell D4,E4,…: the next cell once the last toss has landed and laid
			if not view.rolling() and not view.tossing() and _frames - _war_at >= 12:
				_war_chart_click(view, _war_cells_more.pop_front())
				_war_at = _frames
			return
		# the requested sheet is laid, the roll is over; let its ink settle
		var laid := _war_sheet < 0 or view.sheet_index() == _war_sheet
		if laid and not view.rolling() and not view.tossing() and _frames - _war_at >= 12:
			if _war_zoom > 0.0:
				var focus := Vector2(-1, -1)
				var on := _war_focus if _war_focus != "" else _war_piece
				if not _war_spread_codes.is_empty():
					focus = Vector2.ZERO   # lean in on the regiments stood out (--war-spread)
					for c: String in _war_spread_codes:
						focus += view.position_of(c) / float(_war_spread_codes.size())
				elif on != "":
					focus = view.position_of(on)
				elif _war_focus_px.x >= 0.0:
					focus = _war_focus_px
				view.lean_to(_war_zoom, focus)
				print("war: leant to %.2f m" % view.camera_rig().distance)
			if _war_turn != 0.0:
				var mid := Vector2(view.size) * 0.5
				var px := -_war_turn / session.kernel.data.bal("war_cam_turn_deg_per_px")
				_real_right_drag(view, mid - Vector2(px * 0.5, 0.0), mid + Vector2(px * 0.5, 0.0))
				print("war: yaw=%.1f" % view.camera_rig().yaw_deg)
			_war_to(3)
	elif _war_phase == 3:
		if _frames - _war_at < 6:
			return
		if _war_board:
			var cam := view.get_node("%Camera") as Camera3D
			var panel := view.get_node("%BoardPanel") as Node3D
			var at := cam.unproject_position(panel.global_position) / view.window_scale()
			_real_click(view, at)
			print("war: board click at %s mode=%s" % [at, view.board.mode])
		if _war_piece != "" and not _war_piece_clicked:
			_war_piece_clicked = true
			var at: Variant = view.screen_pos_of_px(view.position_of(_war_piece))
			if at == null:
				push_error("war: piece %s not in view" % _war_piece)
			else:
				_real_click(view, at)
			print("war: piece=%s sheet=%d at=%s selected=%s sel=%s" % [_war_piece, view.sheet_index(), at,
				view.selected_army(), view.plan_input().sel])
			_war_at = _frames   # the docked book lays itself out before the next real input
			return
		var roll := screen.get_node("%ToolRoll") as WarToolRoll
		if _war_box:
			_war_box_select(view, roll)
		if _war_plan_select != "":
			_war_select_red(view)
		if _war_drag.x >= 0.0:
			_war_draw_order(screen, view, roll)
		for spec: PackedStringArray in _war_plan_draw:
			if spec.size() != 5:
				continue
			var sk := spec[0].split(":")
			var side := sk[0] if sk.size() == 2 else "blue"
			var kind := sk[sk.size() - 1]
			var slot := roll.slot(kind, side)
			_real_click(slot, slot.size * 0.5)
			var a := Vector2(view.size) * Vector2(float(spec[1]), float(spec[2]))
			if spec[1] == "sel":
				a = _red_spot(view) + Vector2(18, 0)   # from beside the red selection ("sel,_")
			var b := Vector2(view.size) * Vector2(float(spec[3]), float(spec[4]))
			_real_path(view, [a, a.lerp(b, 0.5) + (b - a).orthogonal() * 0.08, b] if kind == "arrow" else [a, b])
			print("war plan: drew %s:%s strokes=%d in hand=%s why=%s" % [side, kind, session.kernel.state.war_plans.strokes.size(),
				view.plan_input().tool.in_hand(), slot.why])
		if _war_plan_menu.x >= 0.0:
			var at := Vector2(view.size) * _war_plan_menu
			_real_right_drag(view, at, at)
			print("war plan: menu open=%s" % (screen.get_node("%GroundMenu") as PopupMenu).visible)
		if _war_plan_hover:
			var here := session.kernel.state.war_plans.pieces_in(session.kernel.data, view.sheet_rect())
			for id: String in here:
				var on: Variant = view.screen_pos_of_px(here[id].at_px(session.kernel.data))
				if on != null:
					_real_move(view, on)
					print("war plan: hover on %s at %s" % [id, on])
					break
		if _war_hover.x >= 0.0:
			_real_move(view, Vector2(view.size) * _war_hover)
			print("war: hover at %s" % (Vector2(view.size) * _war_hover))
		_war_to(4)
	elif _war_phase == 4:
		if _war_plans_demo and _frames - _war_at == 1:
			print("war plans on sheet: pieces=%d built=%d strokes=%d rev=%d" % [session.kernel.state.war_plans.pieces_in(session.kernel.data, view.sheet_rect()).size(),
				view.plan_pieces().get_child_count(), session.kernel.state.war_plans.strokes_in(session.kernel.data, view.sheet_rect()).size(), session.kernel.state.war_plans.rev])
		if (_war_hover.x >= 0.0 or _war_plan_hover) and _frames - _war_at < ceili(session.kernel.data.bal("war_hover_delay_s") * 120.0) + 10:
			return   # a 120 Hz display's frames: the slip has come up
		if _frames - _war_at < 6:
			return
		if _war_board and _frames - _war_at < ceili(session.kernel.data.bal("war_board_fly_s") * 120.0) + 10:
			return   # a 120 Hz display's frames: the flight to the easel is over
		if _war_board_click.x >= 0.0:
			_real_click(view, Vector2(view.size) * _war_board_click)
			print("war: board mode=%s missive open=%s selected=%d" % [view.board.mode,
				_root.missive_screen().visible, _root.missive_screen().selected()])
		if _war_plan_place:
			var gm := screen.get_node("%GroundMenu") as PopupMenu
			gm.hide()   # PopupMenu.activate_item's order: hidden first, then id_pressed
			gm.id_pressed.emit(WarPlanDesk.PLACE)
			print("war plan: form open=%s" % (screen.get_node("%PlanForm") as Control).visible)
		var menu := screen.orders()
		for v: Vector2 in _war_via:
			# Add waypoint on the confirm panel, then the next point on the table
			if menu.shown_confirm() != null:
				var add := menu.shown_confirm().add_button()
				_real_click(add, add.size * 0.5)
			_real_click(view, Vector2(view.size) * v)
			print("war: via %s waypoints=%s pending=%s" % [Vector2(view.size) * v, menu.waypoints(), menu.pending()])
		if _war_bend.x >= 0.0 and menu.shown_confirm() != null:
			var pts: Array = [view.position_of(menu.aiming())]
			pts.append_array(menu.waypoints())
			pts.append(menu.pending())
			var grab: Variant = view.screen_pos_of_px(_last_leg_middle(pts))
			if grab != null:
				_real_drag(view, grab, Vector2(view.size) * _war_bend)
			print("war: bent from %s waypoints=%s" % [grab, menu.waypoints()])
		if _war_supply and menu.shown_confirm() != null:
			_war_click_supply(view, menu)
		if _war_supply_town != "" and menu.shown_confirm() != null:
			_war_pick_supply_town(view, menu)
		if _war_supply_list and menu.shown_confirm() != null:
			for o: Dictionary in menu.shown_confirm().shown_supply():
				print("war: supply row %s%s%s" % [o["label"], " [pressed]" if bool(o["selected"]) else "",
					" — greyed: " + String(o["why"]) if bool(o["disabled"]) else ""])
			var list := menu.shown_confirm().get_node("%SupplyTown") as OptionButton
			_real_click(list, list.size * 0.5)
		if _war_commit and menu.shown_confirm() != null:
			var marching := menu.marching()
			var ok := menu.shown_confirm().confirm_button()
			_real_click(ok, ok.size * 0.5)
			print("war: committed %s drafts=%s" % [marching, marching.map(func(c: String) -> Dictionary: return WarDraft.of(session.kernel.state, c).to_dict())])
			if _war_edit and not marching.is_empty():
				_war_edit_code = String(marching[0])
				_war_to(7)
				return
		if _war_folio != "":
			var folio := screen.get_node_or_null("%Folio") as WarFolioPanel
			if folio == null:
				print("war: no folio yet")
			else:
				if not folio.is_full():
					# the docked page's + holds the whole book up (a real click)
					var big := folio.get_node("%DockEnlarge") as Button
					_real_click(big, big.size * 0.5)
					print("war: folio held up=%s" % folio.is_full())
				_war_folio_inner = _war_folio != "full"   # its tabs are clicked once the book is laid out
		_war_to(10 if _war_deploy != "" or _war_leave != "" else 5)
	elif _war_phase == 7 and _frames - _war_at >= 8:
		# the draft's pennant clicked for real: its route menu
		for h: Dictionary in (view.get_node("%Pennants") as WarPennants).screen_hits(view.get_node("%Camera"), view.window_scale()):
			if String(h["code"]) == _war_edit_code:
				_real_click(view, (h["rect"] as Rect2).get_center())
				break
		print("war: pennant menu open=%s" % screen.orders().visible)
		_war_to(8)
	elif _war_phase == 8 and _frames - _war_at >= 4:
		var menu := screen.orders()
		menu.hide()   # PopupMenu.activate_item's order: hidden first, then id_pressed
		menu.id_pressed.emit(ArmyOrderMenu.EDIT)
		print("war: edit route aiming=%s confirm=%s waypoints=%s" % [menu.aiming(), menu.shown_confirm() != null, menu.waypoints()])
		_war_to(5)
	elif _war_phase == 5 and _war_task and _frames - _war_at >= 6:
		_war_task = false
		var send := screen.get_node("%Folio").get_node("%SendTask") as Button
		_real_click(send, send.size * 0.5)
		print("war: task sent, couriers=%d" % session.kernel.state.couriers.size())
		_war_to(5)
	elif _war_phase == 5 and _war_folio_inner and _frames - _war_at >= 6:
		_war_folio_inner = false
		_war_folio_click(screen.get_node("%Folio"))
		_war_to(5)   # the shot waits from the click
	elif _war_phase == 5 and _frames - _war_at >= 40 + _war_wait + (ceili(session.kernel.data.bal("war_explode_s") * 120.0)   # a 120 Hz display's frames
			if _war_folio == "explode" else 0):
		_war_sync("room")
		_moment("war")
		_war_to(6)
	elif _war_phase == 10 and _frames - _war_at >= 12:
		var scroll := screen.get_node("%Deploy") as WarDeployScroll
		if _war_leave != "":
			var tab := _root.bottom_bar().button(_war_leave)
			_real_click(tab, tab.size * 0.5)
			print("war: leave by %s — asked=%s drafts=%s" % [_war_leave, screen.asking_leave(),
				WarDrafts.codes(session.kernel.state)])
			_war_to(5)
		else:
			_real_click(scroll.button(), scroll.button().size * 0.5)
			print("war: scroll disabled=%s review=%s lines=%d" % [scroll.button().disabled, scroll.review_open(),
				scroll.line_labels().size()])
			_war_to(11 if _war_deploy != "review" else 5)
	elif _war_phase == 11 and _frames - _war_at >= 20:
		var seal := (screen.get_node("%Deploy") as WarDeployScroll).get_node("%Seal") as Button
		_real_click(seal, seal.size * 0.5)
		_war_to(12)
	elif _war_phase == 12:
		var scroll := screen.get_node("%Deploy") as WarDeployScroll
		if _war_deploy == "seal" and scroll._phase == "press" \
				and scroll._t >= session.kernel.data.bal("war_deploy_press_s") * 0.7:
			_moment("war")
			_war_to(6)
		elif _war_deploy == "sent" and not scroll.sealing() and _frames - _war_at >= 30:
			print("war: sent — drafts=%s couriers=%d" % [WarDrafts.codes(session.kernel.state), session.kernel.state.couriers.size()])
			_war_to(5)


var _war_edit_code := ""
var _war_spread_codes: Array = []


## The harness's own setup (--war-spread N): N land regiments of the realm
## stood side by side in the field near the focus, a few km apart, on land.
func _seed_war_spread() -> void:
	session.fixture(func(st: GameState) -> void: ArmySystem.ensure(session.kernel.data, st))
	var codes: Array = []
	for r: Unit in Units.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		if not r.is_naval and ArmyRoute.base_pace_km(session.kernel.data, r) > 0:
			codes.append(r.regiment_code)
	var lead := _war_focus if _war_focus != "" else String(codes[0])
	var at := Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, lead, session.kernel.state))
	var k := MapCoords.px_per_unit(session.kernel.data)
	var placed := 0
	for c: String in codes:
		if placed >= _war_spread:
			break
		for tries in 12:
			var p := at + Vector2(-6.0 + 6.0 * placed + tries * 0.7, 9.0 + tries * 1.3) * k
			var cell := MapEconomy.cell_at(session.kernel.data, p)
			if cell >= 0 and not MapTerrain.is_water(session.kernel.data.cells[cell]) and ArmyTerrain.town_at(session.kernel.data, p) == "":
				var m := MapCoords.pack_to_metres(session.kernel.data, p)
				session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, c).x_m = m.x)
				session.fixture(func(s: GameState) -> void: Regiment.edit_of(s, c).y_m = m.y)
				_war_spread_codes.append(c)
				placed += 1
				break
	session.fixture()
	if _war_sheet < 0 and not _war_spread_codes.is_empty():
		_war_sheet = WarSheets.sheet_of(session.kernel.data, Units.position_of(session.kernel.data, session.kernel.state,
			Units.row(session.kernel.data, String(_war_spread_codes[0]), session.kernel.state)))
	print("war spread: ", _war_spread_codes)


## --hold-line N: N land
## regiments stood in the field (the --war-spread seeding), each holding its
## ground in the hold stance facing south, held camp_after_days already, and
## the 3D map pointed at their middle (--at3d unless given).
func _seed_hold_line() -> void:
	_war_spread = _hold_line
	_seed_war_spread()
	var mid := Vector2.ZERO
	var hold_days := int(session.kernel.data.bal("camp_after_days"))
	session.fixture(func(st: GameState) -> void:
		for c: String in _war_spread_codes:
			var e := Regiment.edit_of(st, c)
			e.order = ArmySystem.ORDER_GARRISON
			e.dest_x_m = e.x_m
			e.dest_y_m = e.y_m
			e.stance = _hold_stance
			e.facing_deg = 90
			e.hold_days = hold_days)
	for c: String in _war_spread_codes:
		mid += Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, c, session.kernel.state))
	if not _war_spread_codes.is_empty():
		mid /= float(_war_spread_codes.size())
		if _at3d.x < 0.0:
			_at3d = mid
	session.fixture()
	print("hold line: ", _war_spread_codes, " at ", mid)


## --war-hint: a spy report of foreign men a few km off the focus, come in.
func _seed_war_hint() -> void:
	var at := Vector2(-1, -1)
	for q: Dictionary in WarRoom.pieces(session.kernel.data, session.kernel.state):
		if not bool(q["naval"]) and (_war_focus == "" or String(q["code"]) == _war_focus):
			at = q["at"]
			break
	var k := MapCoords.px_per_unit(session.kernel.data)
	var spot := at + Vector2(24.0, -5.0) * k if _war_focus_px.x < 0.0 else _war_focus_px
	var id: int = session.fixture(func(st: GameState) -> Variant: return MissiveLog.add(session.kernel.data, st, Missive.new("spy", "credible", st.absolute_day(),
		MapTarget.point(spot), "Spy report — " + MapManors.place_label(session.kernel.data, st, spot),
		[Missive.Span.new("troops_foreign", "Foreign men", 1800, 2600)])))
	print("war hint: report %d at %s" % [id, spot])


## --war-box: a real click on the blue row's crayon (ours lit, nothing in hand),
## then a real plain drag round the spread regiments' pieces.
func _war_box_select(view: WarRoomView, roll: WarToolRoll) -> void:
	var stick := roll.slot("blue", "blue")
	if stick != null:
		_real_click(stick, stick.size * 0.5)
	var box := Rect2()
	var any := false
	for c: String in (_war_spread_codes if not _war_spread_codes.is_empty() else [_war_piece]):
		var at: Variant = view.screen_pos_of_px(view.position_of(c))
		if at != null:
			box = Rect2(at, Vector2.ZERO) if not any else box.expand(at)
			any = true
	if not any:
		print("war: nothing to box")
		return
	var from := Vector2(-1, -1)
	var to := Vector2(-1, -1)
	for g: float in [44.0, 60.0, 80.0, 30.0]:
		var bx := box.grow(g)
		var corners := [bx.position, Vector2(bx.end.x, bx.position.y), bx.end, Vector2(bx.position.x, bx.end.y)]
		for i in 4:
			var c: Vector2 = corners[i]
			if from.x < 0.0 and view.pack_at(c).x >= 0.0 and view.piece_under(c) == "":
				from = c
				to = corners[(i + 2) % 4]
	if from.x < 0.0:
		print("war: no corner of open table to start the box")
		return
	box = Rect2(from, Vector2.ZERO).expand(to)
	_real_path(view, [from, from.lerp(to, 0.5), to], false, _war_box_hold)
	print("war: boxed %s -> sel=%s" % [box, view.plan_input().sel])


## --war-plan-select: a real click on the first supposed piece or intel hint.
func _war_select_red(view: WarRoomView) -> void:
	var at: Variant = null
	if _war_plan_select == "hint":
		var hints := view.plan_input().hints_on_sheet()
		at = view.screen_pos_of_px(hints[0]["at"]) if not hints.is_empty() else null
	else:
		var ps := session.kernel.state.war_plans.pieces_in(session.kernel.data, view.sheet_rect()).values()
		at = view.screen_pos_of_px(ps[0].at_px(session.kernel.data)) if not ps.is_empty() else null
	if at == null:
		print("war: no %s to select" % _war_plan_select)
		return
	_real_click(view, at)
	print("war: selected %s -> %s %s" % [_war_plan_select, view.plan_input().sel_side, view.plan_input().sel])


## Where the red selection's first stands on the screen.
func _red_spot(view: WarRoomView) -> Vector2:
	var sel := view.plan_input().sel
	if sel.is_empty():
		return Vector2(view.size) * 0.5
	var id := String(sel[0])
	var px: Vector2 = WarRoom.hint_of(session.kernel.data, session.kernel.state, id).get("at", Vector2.ZERO) if id.begins_with("h") \
		else session.kernel.state.war_plans.pieces[id].at_px(session.kernel.data)
	var at: Variant = view.screen_pos_of_px(px)
	return at if at != null else Vector2(view.size) * 0.5


## --war-drag: the blue row's arrow, then a real stroke from the selection
## along a gentle bend to the point.
func _war_draw_order(screen: WarRoomScreen, view: WarRoomView, roll: WarToolRoll) -> void:
	var slot := roll.slot("arrow", "blue")
	_real_click(slot, slot.size * 0.5)
	var from := Vector2.ZERO
	var n := 0
	for c: Variant in view.plan_input().sel:
		var at: Variant = view.screen_pos_of_px(view.position_of(String(c)))
		if at != null:
			from += at
			n += 1
	if n == 0:
		print("war: no selection to draw a march for (arrow why=%s)" % slot.why)
		return
	from /= float(n)
	var to := Vector2(view.size) * _war_drag
	if _war_drag_px.x >= 0.0:
		var on: Variant = view.screen_pos_of_px(_war_drag_px)
		if on != null:
			to = on
	var bend := from.lerp(to, 0.5) + (to - from).orthogonal() * (0.0 if _war_drag_px.x >= 0.0 else 0.15)   # a pack end: drawn straight
	_real_path(view, [from, from.lerp(bend, 0.5), bend, bend.lerp(to, 0.5), to])
	var menu := screen.orders()
	print("war: drew the march for %s -> aiming=%s marching=%s waypoints=%s confirm=%s" % [view.plan_input().sel,
		menu.aiming(), menu.marching(), menu.waypoints(), menu.shown_confirm() != null])


## --war-supply-town: the town chosen through the confirm's select_supply (a documented exception: the list's popup takes no pushed input); "off"
## takes the lit town nearest the laid sheet's rect yet off it (its road enters
## the sheet at the exit mark).
func _war_pick_supply_town(view: WarRoomView, menu: ArmyOrderMenu) -> void:
	var town := _war_supply_town
	_war_supply_town = ""   # once: the caller runs every frame the confirm stands
	if town == "off":
		var best_d := INF
		town = ""
		var rect := view.sheet_rect()
		for t: String in view.aim.supply_towns:
			if String(view.aim.supply_towns[t]) != "":
				continue
			var b := session.kernel.data.burgs[t]
			var p := b.at
			if rect.has_point(p):
				continue
			var d := p.distance_to(rect.get_center())
			if d < best_d:
				best_d = d
				town = t
	if town == "":
		print("war: no lit town off the sheet")
		return
	# DOCUMENTED EXCEPTION to real input: the Supply from list's popup is an embedded PopupMenu window
	# whose rows take no pushed pointer or key here (a click opens it, a sweep never hovers a row, keys
	# never move its focus before the shot), so the row is taken through the panel's select_supply,
	# the very call the list's item-selected signal ends in.
	menu.shown_confirm().select_supply(town)
	print("war: supply town %s -> choice=%s road=%d pts" % [town, menu.supply_choice(), view.aim.supply_road.size()])


## --war-supply: a real click on the lit town nearest the march's end.
func _war_click_supply(view: WarRoomView, menu: ArmyOrderMenu) -> void:
	var best := ""
	var best_d := INF
	var end: Variant = view.screen_pos_of_px(menu.pending())
	for t: String in view.aim.supply_towns:
		if String(view.aim.supply_towns[t]) != "":
			continue
		var bg := session.kernel.data.burgs[t]
		var at: Variant = view.screen_pos_of_px(bg.at)
		if at == null or end == null or not Rect2(Vector2.ZERO, view.size).grow(-30).has_point(at):
			continue
		var d := (at as Vector2).distance_to(end)
		if d < best_d and SupplyLines.town_of(session.kernel.state, menu.aiming()) != t:
			best_d = d
			best = t
	if best == "":
		print("war: no lit town on the table")
		return
	var b := session.kernel.data.burgs[best]
	_real_click(view, view.screen_pos_of_px(b.at))
	print("war: supply from %s -> choice=%s road=%d pts" % [best, menu.supply_choice(), view.aim.supply_road.size()])


## Each regiment's place three ways, in pack px: the kernel's, the 3D map's
## drawn piece and the room's piece (when laid), with the day and its share.
func _war_sync(when: String) -> void:
	var mv: Map3DView = _root.current_screen.map3d_view() if _root.current_screen.has_method("map3d_view") else null
	var drawn: Dictionary = mv.unit_pack_positions() if mv != null else {}
	var room := _root.war_room_screen().view().piece_pack_positions()
	print("war sync (%s): day=%d share=%.3f clock=%d held=%s" % [when, session.kernel.state.absolute_day(),
		session.clock.day_progress, session.clock.speed, session.clock.held])
	for reg: Unit in Units.regiments_of(session.kernel.data, session.kernel.data.resolve_realm("player_realm"), session.kernel.state):
		var code := reg.regiment_code
		var eng := Units.position_of(session.kernel.data, session.kernel.state, reg)
		var d: Variant = drawn.get(code)
		var r: Variant = room.get(code)
		print("  %s engine=%s map=%s room=%s map-engine=%.2f px room-map=%s" % [code, eng, d, r,
			(d as Vector2).distance_to(eng) if d != null else -1.0,
			"%.3f px" % (r as Vector2).distance_to(d) if r != null and d != null else "-"])



## --war-folio's click inside the held-up book: a drill tab, an arms button or Take apart.
func _war_folio_click(folio: Node) -> void:
	if _war_folio == "explode":
		var b := folio.get_node_or_null("%TakeApart") as Button
		if b == null:
			print("war: no Take apart button yet")
		else:
			_real_click(b, b.size * 0.5)
	elif _war_folio.begins_with("arm:"):
		# an arms button of the left page, by its arm key (arm:artillery)
		var hit_arm := false
		for t: Button in folio.get_node("%Arms").get_children():
			if String(t.get_meta("arm")) == _war_folio.substr(4):
				_real_click(t, t.size * 0.5)
				hit_arm = true
		if not hit_arm:
			print("war: no arms button '%s'" % _war_folio)
	else:
		var drills := folio.get_node_or_null("%Drills")
		var hit := false
		if drills != null:
			for t: Button in drills.get_children():
				if String(t.text).to_lower().contains(_war_folio):
					_real_click(t, t.size * 0.5)
					hit = true
		if not hit:
			print("war: no drill tab '%s' yet" % _war_folio)


func _war_to(phase: int) -> void:
	_war_phase = phase
	_war_at = _frames


## --play-days, then --missives: seal each report as the player would, press
## play again, stop after N days; then open the board and pick a letter.
func _missive_step() -> void:
	var pop := _root.report_popup()
	if pop.visible:
		_moment("report")
	if _play_from >= 0 and _play_done < 0 and _play_days >= 0:
		if pop.visible and _shot_on != "report":
			if not pop.has_meta("snap_sealed"):
				pop.set_meta("snap_sealed", true)
				print("report: %s" % String(pop.get_node("%ReportTitle").text))
				_real_click(pop.seal_button(), pop.seal_button().size * 0.5)
				_moment("flight")
		elif not pop.visible:
			if pop.has_meta("snap_sealed"):
				pop.remove_meta("snap_sealed")
			if session.kernel.state.absolute_day() - _play_from >= _play_days:
				session.clock.set_speed(0)
				_play_done = _frames
				print("play done: day=%d missives=%s" % [session.kernel.state.absolute_day(),
					session.kernel.state.missives.map(func(m: Missive) -> String:
						return "%s/%s" % [m.column, m.title])])
			elif session.clock.speed == 0 and _root.reports.pending.is_empty() \
					and _shot_on != "flight":
				session.clock.set_speed(_speed)
	if _missives == "":
		return
	var start := _play_done if _play_days >= 0 else 30
	if start < 0:
		return
	var board := _root.missive_screen()
	if _frames == start + 60:
		var tab := _root.bottom_bar().button("MISSIVE")
		_real_click(tab, tab.size * 0.5)
		print("missives: board open=%s" % board.visible)
	elif _frames == start + 64:
		var notes := board.find_child(_missives.capitalize() + "Notes", true, false) as Container
		for c in notes.get_children():
			if c is Button:
				_real_click(c, (c as Button).size * 0.5)
				break
		print("missives: selected=%d desk=%s" % [board.selected(), board.desk_text().replace("\n", " | ")])
		_moment("board")
	elif _frames == start + 68 and _show_on_map:
		var b := board.show_on_map_button()
		_real_click(b, b.size * 0.5)
		var title := _root.current_screen.detail_panel().find_child("Title", true, false) as Label
		print("show-on-map: board open=%s card=%s" % [board.visible, title.text if title != null else "?"])
		_moment("card")


## Every visible control under `n` that carries a tooltip, in tree order.
func _tooltipped(n: Node, out: Array[Control]) -> void:
	if n is Control and (n as Control).is_visible_in_tree() and (n as Control).tooltip_text != "":
		out.append(n)
	for c in n.get_children():
		_tooltipped(c, out)


## A real click on sheet `id`'s cell of the index chart (--war-cell); its index, -1 when none.
func _war_chart_click(view: WarRoomView, id: String) -> int:
	for s: Dictionary in WarSheets.series(session.kernel.data):
		if String(s["id"]) == id:
			var cam := view.get_node("%Camera") as Camera3D
			var chart := view.get_node("%IndexChart") as MeshInstance3D
			var p := WarRoomWall.chart_point(chart, WarIndexChart.uv_of_cell(session.kernel.data, s).get_center())
			var at := cam.unproject_position(p) / view.window_scale()
			_real_click(view, at)
			print("war: chart click on %s at %s tossing=%s held=%s" % [id, at, view.tossing(), view.tray_sheets()])
			return int(s["index"])
	print("war: no sheet %s" % id)
	return -1


## The king's own siege, before the town's card or the WAR ROOM opens.
func _stage_crown_siege() -> void:
	var siege := BattleStage.stage_crown_siege(session, _battle_case == "crown_siege")
	if _war_room and _war_piece == "":
		_war_piece = siege.near
		_war_focus = siege.near
		if _war_sheet < 0:
			_war_sheet = WarSheets.sheet_of(session.kernel.data, Units.position_of(session.kernel.data, session.kernel.state,
				Units.row(session.kernel.data, siege.near, session.kernel.state)))
	if _war_room and _battle_case == "siege_eve" and _war_drag.x < 0.0 and _war_drag_px.x < 0.0:
		_war_drag_px = session.kernel.data.burgs[siege.town].at
		_war_drag = Vector2(0.5, 0.5)
	if _town == "siege":
		_town = siege.town


## Put one real hostile column within contact range, then use the game day
## entry point (tools/screens/battle_stage.gd). No fake panel or hand-written battle result in a screenshot.
func _stage_battle_encounter() -> void:
	if _battle_raise != "" and BattleStage.raise(session, _battle_raise, _battle_arm) == "":
		return
	var militia := _battle_case in ["militia", "militia_fight"]  # the siege that raises a town militia, framed on it
	var own := BattleStage.stage_militia(session, _battle_case == "militia_fight") if militia else BattleStage.stage(session, _battle_arm, _battle_foe, _battle_skip, _battle_apart)
	_battle_own = own
	if _battle_king and own != "":
		var at := Units.at_m(session.kernel.data, session.kernel.state, own)
		session.fixture(func(s: GameState) -> void:
			var king := King.edit_of(s)
			king.stand(at)
			king.follow_code = own
			king.travel_state = King.FOLLOWING)
	# the staged unit was put on its ground, it did not march there: its piece is built anew, or its
	# figures (and its commander with them) would walk in from its camp for the whole stand-off
	var staged: Map3DLayerUnits = _root.current_screen.map3d_view()._units \
		if own != "" and _root.current_screen != null and _root.current_screen.has_method("map3d_view") else null
	if staged != null:
		staged._build.drop(own)
		staged._build.live.erase(own)  # a hidden layer (symbols) re-cuts its drawn set only when shown again
	if (_battle_case == "militia_fight" or _battle_apart > 1) and _speed >= 0:
		_start_clock()  # an encounter stopped the clock: play the assault on
	if own != "" and (_battle_arm != "" or militia) and _zoom3d > 0.0 and _at3d.x < 0.0:
		_at3d = Units.position_of(session.kernel.data, session.kernel.state, Units.row(session.kernel.data, own, session.kernel.state))
		if _battle_apart > 1:  # the ground between the two
			var march := Units.record(session.kernel.state, own)
			_at3d = MapCoords.metres_to_pack(session.kernel.data, Vector2i((Vector2(march.at()) + Vector2(march.dest_x_m, march.dest_y_m)) * 0.5))
		_battle_frame = true


## The envoys' answer (--envoys, else no terms) by a real click, and when its result is read.
func _answer_envoys() -> void:
	var answer := _envoys if _envoys != "" else BattleEnvoys.REFUSE
	if _click_parley(answer.replace(":", "_") + "*") and answer != BattleEnvoys.REFUSE:
		_envoys_read = _frames + ENVOYS_READ_FRAMES


## No champion, then the king's rite (--rite); once clicked the answer is done with.
func _answer_rite(step: String) -> void:
	if step != BattleKingsRite.STEP:
		if not _click_parley(BattleKingsRite.PASS) and _click_parley("refuse"):   # a call is refused, and its result read
			_envoys_read = _frames + ENVOYS_READ_FRAMES
	elif _rite_next < 0:
		_rite_next = _frames + RITE_FRAMES
	elif _frames < _rite_next:
		return
	elif _rite.begins_with("raise") and _click_parley("raise"):
		_rite_next = _frames + RITE_FRAMES
		if _rite == "raise":
			_rite = "wait"
	elif _rite != "wait" and _click_parley(_rite):
		_rite = "wait"


## A real click on the parley window's first shown button named like `pattern`; whether there was one.
func _click_parley(pattern: String) -> bool:
	var panel := _root.find_child("BattleParleyPanel", true, false) as Control
	if panel == null or not panel.visible:
		return false
	for b: Node in panel.find_children(pattern, "Button", true, false):
		if (b as Control).is_visible_in_tree():
			_real_click(b as Control, (b as Control).size * 0.5)
			print("parley: clicked %s at frame %d" % [b.name, _frames])
			return true
	return false


## Frame first, then orbit the same ground target without touching campaign state.
func frame_camera(view: Map3DView) -> void:
	if view._ctx == null:
		return
	if _at3d.x >= 0.0:
		view.look_at_pack(_at3d, _zoom3d)
	else:
		view.look_at_home(_zoom3d)
	var rig := view._rig
	rig.place(view._ctx.cam.target, view._ctx.cam.distance, _yaw3d)


## Frozen captures accept presentation flags only; validation is callable without a world.
func battle_save_options(args: PackedStringArray) -> Dictionary:
	for index in args.size():
		var flag := args[index]
		if flag not in ["--zoom3d", "--yaw3d"]:
			continue
		if index + 1 >= args.size() or not args[index + 1].is_valid_float():
			return {"error": "invalid/missing numeric capture option: " + flag}
		var value := float(args[index + 1])
		if not is_finite(value) or (flag == "--zoom3d" and value <= 0.0) \
				or (flag == "--yaw3d" and (value < 0.0 or value >= 360.0)):
			return {"error": "capture option out of range: " + flag}
	if args.has("--yaw3d") and not args.has("--zoom3d"):
		return {"error": "--yaw3d requires --zoom3d"}
	if not args.has("--battle-save"):
		return {"error": "--group-evidence requires --battle-save"} if args.has("--group-evidence") else {}
	var options: Dictionary = {}
	var allowed := ["--screen", "--resolution", "--battle-save", "--group-evidence", "--out", "--zoom3d", "--yaw3d", "--at3d", "--set"]
	var i := 0
	while i < args.size():
		var flag := args[i]
		if flag == "--still":
			options[flag] = true
			i += 1
			continue
		if flag not in allowed or i + 1 >= args.size() or args[i + 1].begins_with("--") or args[i + 1] == "":
			return {"error": "invalid/missing frozen capture option: " + flag}
		if flag == "--set":
			var value := args[i + 1]
			if not value.begins_with("Units:") and not (value.begins_with("res://scenes/map3d/") and value.contains(".tres:")):
				return {"error": "frozen --set accepts map presentation exports only"}
			if value.begins_with("Units:"):
				var eq := value.find("=")
				var property := value.substr(6, eq - 6)
				var layer := Map3DLayerUnits.new()
				var exported := false
				for item: Dictionary in layer.get_property_list():
					if item["name"] == property and int(item["usage"]) & PROPERTY_USAGE_EDITOR \
							and int(item["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
						exported = true
				layer.free()
				if eq <= 6 or not exported:
					return {"error": "--set requires an inspector export"}
		options[flag] = args[i + 1]
		i += 2
	if options.get("--screen", "") != "root" or not options.has("--still") or not options.has("--resolution"):
		return {"error": "--battle-save requires --screen root --resolution WxH --still"}
	var resolution := String(options["--resolution"]).split("x")
	if resolution.size() != 2 or not resolution[0].is_valid_int() or not resolution[1].is_valid_int() \
			or int(resolution[0]) <= 0 or int(resolution[1]) <= 0:
		return {"error": "invalid capture resolution"}
	var input := ProjectSettings.globalize_path(String(options["--battle-save"])).simplify_path()
	var outputs: Array[String] = []
	for flag: String in ["--out", "--group-evidence"]:
		var path := String(options.get(flag, _out if flag == "--out" else ""))
		if path == "":
			continue
		var output := ProjectSettings.globalize_path(path).simplify_path()
		if output == input:
			return {"error": "capture output must not overwrite input save"}
		if output in outputs:
			return {"error": "PNG and evidence need distinct paths"}
		outputs.append(output)
	return options

func _frozen_fail(message: String) -> void:
	push_error("frozen battle capture: " + message)
	Map3DWorldCache.clear()
	set_process(false)
	get_tree().quit(2)

func _frozen_view() -> Map3DView:
	return _root.current_screen.map3d_view() if _root != null and _root.current_screen != null \
		and _root.current_screen.has_method("map3d_view") else null

func _frozen_capture() -> void:
	var view := _frozen_view()
	if view == null or view._ctx == null or view._units == null or view._world == null:
		_shot_frame += 1
		return
	var measured := view._units.group_geometry()
	var final_hash := SaveLoad.state_hash(session.kernel.state)
	var pieces := {}
	for code: String in measured: pieces[code] = view._units.built_piece(code)
	var checked := battle_capture_check(view._ctx, measured, _frozen_loaded_hash, final_hash, pieces)
	if checked.has("error"):
		_frozen_fail(String(checked["error"]))
		return
	var source: Dictionary = checked["source"]
	if FileAccess.get_sha256(_battle_save) != _frozen_file_hash:
		_frozen_fail("frozen input file changed during capture")
		return
	if _save_shot(_out) != OK:
		_frozen_fail("PNG write failed")
		return
	if _group_evidence != "":
		var revision: Array = []
		var git_status := OS.execute("git", ["-C", ProjectSettings.globalize_path("res://"), "rev-parse", "HEAD"], revision)
		var script_hashes: Dictionary = {}
		for path: String in ["scripts/map3d/map3d_battle_groups.gd", "scripts/map3d/map3d_layer_units.gd", "tools/screens/snapshot_screen.gd"]:
			script_hashes[path] = FileAccess.get_sha256("res://" + path)
		var canvas := view.get_global_transform_with_canvas()
		var manifest := {"script_sha256": script_hashes, "elapsed_ms": Time.get_ticks_msec() - _capture_started_ms,
			"fps_at_capture": Engine.get_frames_per_second(), "map_canvas_origin": [canvas.origin.x, canvas.origin.y],
			"map_canvas_scale": [canvas.basis_xform(Vector2.RIGHT).length(), canvas.basis_xform(Vector2.DOWN).length()],
			"input_path": _battle_save, "input_sha256": _frozen_file_hash,
			"raw_state_hash": _frozen_raw_hash, "loaded_state_hash": _frozen_loaded_hash, "final_state_hash": final_hash,
			"loader_migrated": _frozen_raw_hash != _frozen_loaded_hash,
			"pack": session.kernel.data.map_id, "world_path": view._scene_path, "world_meta": view._ctx.meta,
			"resolution": [_res.x, _res.y], "camera": {"distance": view._ctx.cam.distance,
				"target": [view._ctx.cam.target.x, view._ctx.cam.target.y], "yaw": view._ctx.cam.yaw},
			"quality": view.quality_tier(), "quality_values": view._qual.row.columns(), "look_overrides": _frozen_options.get("--set", ""),
			"source": source, "measured": measured, "code_head": String(revision[0]).strip_edges() if git_status == 0 else "unavailable",
			"png_path": ProjectSettings.globalize_path(_out), "png_sha256": FileAccess.get_sha256(_out), "capture_frame": _frames}
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(_group_evidence).get_base_dir())
		var file := FileAccess.open(_group_evidence, FileAccess.WRITE)
		if file == null:
			_frozen_fail("evidence write failed")
			return
		file.store_string(JSON.stringify(manifest, "\t"))
		file.close()
	print("frozen battle capture ok: ", _out)
	Map3DWorldCache.clear()
	set_process(false)
	get_tree().quit()


## Checks the instantiated nodes against permitted source facts, never hidden rows.
## `pieces` ({code: its drawn piece}): each figure stands where Map3DBattleGroups.stand_xz draws its row's point.
func battle_capture_check(ctx: Map3DContext, measured: Dictionary, loaded_hash: String, final_hash: String, pieces := {}) -> Dictionary:
	if loaded_hash != final_hash:
		return {"error": "loaded state changed during capture"}
	var projection := battle_capture_source(ctx)
	if projection.has("error"):
		return projection
	var source: Dictionary = projection["source"]
	for code: String in source:
		var sampled: Dictionary = source[code]
		var rows: Array = sampled["rows"]
		if rows.is_empty() and not measured.has(code):
			source[code] = {"rows": [], "facing_deg": sampled["facing_deg"]}
			continue
		if not measured.has(code) or measured[code].size() != rows.size():
			return {"error": "source/model group count mismatch: " + code}
		var by_slot: Dictionary = {}
		for node: Dictionary in measured[code]:
			if by_slot.has(node["slot"]):
				return {"error": "duplicate model slot: " + code}
			by_slot[node["slot"]] = node
		for row: Dictionary in rows:
			if not by_slot.has(row["slot"]):
				return {"error": "missing model slot: " + code}
			var node: Dictionary = by_slot[row["slot"]]
			for field: String in ["count", "role", "x_m", "y_m"]:
				if node[field] != row[field]:
					return {"error": "source/model field mismatch: " + code + ":" + field}
			var piece: Map3DPiece = pieces.get(code)
			var groups: Array = piece.battle.groups.filter(func(g: Map3DPiece.Group) -> bool: return g.slot == int(row["slot"])) \
				if piece != null and piece.in_battle() else []
			var expected := Map3DBattleGroups.stand_xz(ctx, piece, groups[0]) if not groups.is_empty() \
				else ctx.to_world(MapCoords.metres_to_pack(ctx.repo, Vector2i(int(row["x_m"]), int(row["y_m"]))))
			var actual := Vector2(node["xz_world"][0], node["xz_world"][1])
			var yaw := Map3DUnits.facing_yaw(MapCoords.facing_vector(sampled["facing_deg"]))
			if expected.distance_to(actual) > 0.0001 or absf(wrapf(float(node["yaw_rad"]) - yaw, -PI, PI)) > 0.0001:
				return {"error": "source/model pose mismatch: " + code}
	for code: String in measured:
		if not source.has(code):
			return {"error": "unadmitted model evidence: " + code}
	return {"source": source}


## Fail malformed/legacy inputs before starting the heavy world or overlays.
func battle_capture_source(ctx: Map3DContext) -> Dictionary:
	var source: Dictionary = {}
	var count := 0
	for reg: Unit in ctx.game.regiments():
		var code := reg.regiment_code
		var sampled := Map3DBattleGroups.sample(ctx, ctx.game, code)
		if sampled != null:
			var rows := sampled.groups.map(func(group: Map3DPiece.Group) -> Dictionary: return {"slot": group.slot,
				"count": group.count, "role": group.role, "x_m": group.x_m, "y_m": group.y_m})
			source[code] = {"rows": rows, "facing_deg": sampled.facing_deg}
			count += rows.size()
	return {"source": source} if count > 0 else {"error": "no admitted physical groups"}


## Retain the ordinary dependencies before root starts concurrent requests for them.
func battle_capture_warm(paths: Array) -> String:
	for path: String in paths:
		if not ResourceLoader.exists(path):
			return "missing capture dependency: " + path
		var resource := load(path)
		if resource == null:
			return "cannot load capture dependency: " + path
		_held.append(resource)
	return ""
