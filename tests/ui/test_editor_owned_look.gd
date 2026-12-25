extends SessionTest
## The look lives in the editor: a converted screen's
## scene is what the game draws. Two guards hold it, so neither an agent nor a
## person can quietly put the look back into code:
## 1. a converted script's _ready sets no look (no override, no style, no
##    layout, no art path) — _ready finds nodes, wires them and fills them;
## 2. every look property the scene declares — styles, fonts, sizes, colours,
##    themes, label kinds, art, anchors and offsets — still holds after the
##    screen's _ready, but for the CODE-OWNED ones listed below with why.

const SourceCode := preload("res://tests/source_code.gd")

const SCRIPTS := ["res://scripts/ui/court_screen.gd", "res://scripts/ui/conversation_scene.gd",
	"res://scripts/ui/top_bar.gd", "res://scripts/ui/main_menu.gd", "res://scripts/ui/bottom_bar.gd",
	"res://scripts/ui/news_ticker.gd", "res://scripts/ui/map/map_detail_panel.gd",
	"res://scripts/ui/realm_dashboard.gd", "res://scripts/ui/map/country_panel.gd",
	"res://scripts/ui/military_panel.gd", "res://scripts/ui/manor_master_panel.gd",
	"res://scripts/ui/ledger_screen.gd", "res://scripts/ui/war_room/war_room_screen.gd",
	"res://scripts/ui/war_room/war_folio_panel.gd", "res://scripts/ui/war_room/war_deploy_scroll.gd",
	"res://scripts/ui/war_room/war_leave_prompt.gd", "res://scripts/ui/info_screen.gd",
	"res://scripts/ui/laws_screen.gd", "res://scripts/ui/law_row.gd",
	"res://scripts/ui/battle_encounter_panel.gd", "res://scripts/ui/battle_panel.gd", "res://scripts/ui/battle_order_panel.gd",
	"res://scripts/ui/prisoner_panel.gd", "res://scripts/ui/battle_report_panel.gd",
	"res://scripts/ui/character_dossier.gd"]

## What a converted _ready may never call.
const FORBIDDEN := ["add_theme_stylebox_override", "add_theme_font_override",
	"add_theme_font_size_override", "add_theme_color_override", "add_theme_constant_override",
	"StyleBoxFlat.new", "StyleBoxEmpty.new", "StyleBoxTexture.new",
	"UiPalette.style_", "command_button(",
	"load(\"res://assets", "set_anchors"]
## Writes a converted _ready may never make (a read is fine).
const FORBIDDEN_WRITES := ["offset_[a-z]+\\s*=[^=]", "anchor_[a-z]+\\s*=[^=]",
	"custom_minimum_size\\s*=[^=]"]

## Look properties the guard compares (a prefix, or a whole name).
const LOOK_PREFIXES := ["theme_override_", "anchor_", "offset_"]
const LOOK_NAMES := ["theme", "theme_type_variation", "texture", "art", "color",
	"custom_minimum_size", "z_index"]

## Code-owned, by scene path from the screen's root, and why.
const CODE_OWNED := {
	# the seal grows with who waits to be heard (WaxSeal._refit), leftward
	# and downward from the corner the screen puts it in
	"CouncilHandle": ["custom_minimum_size", "offset_left", "offset_bottom"],
	"Seal/": ["custom_minimum_size"],
	# the bubble sizes itself to its words (SpeechBubble._fit) and stands under
	# the councillor it speaks for (WaxSeal._place_bubble)
	"Seal/Bubble": ["offset_left", "offset_top", "offset_right", "offset_bottom"],
	# the top bar: the figures' change ink is good / bad by the month
	"TopBar/Bar/Row/TallyBoard/Purses/Cell_treasury/Change": ["theme_override_colors/font_color"],
	"TopBar/Bar/Row/TallyBoard/Purses/Cell_strategic/Change": ["theme_override_colors/font_color"],
	"TopBar/Bar/Row/TallyBoard/Purses/Cell_grain/Change": ["theme_override_colors/font_color"],
	"TopBar/Bar/Row/TallyBoard/Purses/Cell_lord_gold/Change": ["theme_override_colors/font_color"],
	"TopBar/Bar/Row/TallyBoard/Purses/Cell_lord_strategic/Change": ["theme_override_colors/font_color"],
	"TopBar/Bar/Row/TallyBoard/Purses/Cell_lord_civil/Change": ["theme_override_colors/font_color"],
	# the talk box is centred on the map, or stands beside the facts column
	# (__place_stage), and is as tall as its beat (_fit_sheet: sheet_height, up to
	# event_sheet_height for an event, both the scene's); it is laid down when the
	# stage opens (_lay_sheet); its opinion line runs in rubric when the speaker's
	# opinion is cold
	"AudienceLayer/Stage": ["offset_left", "offset_right"],
	"AudienceLayer/Stage/TalkSheet": ["custom_minimum_size"],
	"AudienceLayer/Stage/TalkSheet/SheetRow/WordsSide/NameRow/SeatRow/OpinionLine": ["theme_type_variation"],
	# the fade at the foot of the words is placed each frame (ScrollFade)
	"AudienceLayer/SpeechFade": ["offset_left", "offset_top", "offset_right", "offset_bottom"],
	# the person card's opinion is good / bad by its sign (SpeakerDossier)
	"MinisterPanel/MVBox/PersonCard/DossierHead/OpinionRow/OpinionValue": ["theme_override_colors/font_color"],
	# the crown's arms and the house's colour are the live house's
	"TopBar/Bar/Row/TallyBoard/Purses/HouseNameBox/LordCrest": ["texture", "color"],
	# the slip lies in the band between the bookmark groups (place_on_table)
	"NewsTicker/": ["anchor_left", "anchor_top", "anchor_right", "anchor_bottom", "offset_left",
		"offset_top", "offset_right", "offset_bottom"],
	# the card's painting band and its fade are fitted to the card
	# (CardPainting.fit), the scroll's foot fade placed over the scroll each frame,
	# the stat grid's spacing by its kind of card, the shield the holder's
	"Detail/Col/Painting": ["custom_minimum_size"],
	"Detail/Col/Painting/PaintingImage": ["texture", "anchor_left", "anchor_top", "anchor_right",
		"anchor_bottom", "offset_left", "offset_top", "offset_right", "offset_bottom"],
	"Detail/Over/ScrollFade": ["offset_left", "offset_top", "offset_right", "offset_bottom"],
	"Detail/Col/CardScroll/CardBody/Stats": ["theme_override_constants/v_separation"],
	"Detail/Col/CardScroll/CardBody/Head/Shield": ["texture", "color"],
	# the hovered kingdom's own colour
	"Country/Head/Swatch": ["color"],
	# the title's arms are the preview reign's crown's
	"TopBar/Brand/Row/ArmsDisc/TitleArms": ["texture", "color"],
}

func test_a_converted_ready_sets_no_look() -> void:
	for path: String in SCRIPTS:
		var body := _function_body(SourceCode.of(path), "_ready")
		assert_ne(body, "", path + " has a _ready")
		for bad: String in FORBIDDEN:
			assert_false(body.contains(bad), "%s's _ready sets the look in code (%s): put it in the scene" % [path, bad])
		for pattern: String in FORBIDDEN_WRITES:
			var re := RegEx.create_from_string(pattern)
			var hit := re.search(body)
			assert_null(hit, "%s's _ready lays out in code (%s): put it in the scene" % [path,
				hit.get_string() if hit != null else ""])

func test_the_court_keeps_its_scenes_look() -> void:
	var r := _root()
	_start(r)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(3)
	_assert_scene_holds(r.current_screen, "res://scenes/screens/court.tscn")
	_assert_scene_holds(r.current_screen.get_node("%TopBar"), "res://scenes/hud/top_bar.tscn", "TopBar/")
	_assert_scene_holds(r.bottom_bar(), "res://scenes/hud/bottom_bar.tscn", "BottomBar/")
	_assert_scene_holds(r.current_screen.get_node("%CouncilHandle"), "res://scenes/war_table/council_seal.tscn", "Seal/", 8)
	_assert_scene_holds(r.news_ticker(), "res://scenes/hud/news_ticker.tscn", "NewsTicker/")
	_assert_scene_holds(r.current_screen.find_child("RealmDashboard", true, false),
		"res://scenes/panels/realm_dashboard.tscn", "Dashboard/")
	_assert_scene_holds(r.current_screen.find_child("CountryPanel", true, false),
		"res://scenes/panels/country_panel.tscn", "Country/", 8)
	_assert_scene_holds(r.current_screen.find_child("MilitaryPanel", true, false),
		"res://scenes/panels/military_panel.tscn", "Host/", 5)
	_assert_scene_holds(r.current_screen.find_child("ManorMasterPanel", true, false),
		"res://scenes/panels/manor_master_panel.tscn", "Manors/", 5)
	var detail: MapDetailPanel = r.current_screen.detail_panel()
	detail.show_manor(int(MapManors.manors_of_province(session.kernel.data,
		MapManors.home_province(session.kernel.data, session.kernel.state), session.kernel.state)[0]))
	await wait_process_frames(2)
	_assert_scene_holds(detail, "res://scenes/panels/map_detail_panel.tscn", "Detail/")
	# the scene's layout, moved in the editor, still starts the columns under the bar
	var bar: TopBar = r.current_screen.get_node("%TopBar")
	for n in ["%LogPanel", "%MapPanel", "%SidePanel"]:
		assert_gte((r.current_screen.get_node(n) as Control).offset_top, bar.bar_height() + 3.0,
			n + " starts under the top bar")

## The laws screen and a row of it: code
## sets no look on either — only words, values, which rows and titles show and
## which buttons are greyed. (A row's menu popup wears CardMenuPopup from code:
## a popup is no scene node, so the scene cannot declare it.)
func test_the_laws_screen_keeps_its_scenes_look() -> void:
	var r := _root()
	_start(r)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	r.tools.toggle_laws()
	await wait_process_frames(3)
	var laws := r.laws_screen()
	assert_true(laws.visible)
	_assert_scene_holds(laws, "res://scenes/screens/laws_screen.tscn", "Laws/")
	var row := laws.row("tax_rate")
	_assert_scene_holds(row, "res://scenes/panels/law_row.tscn", "LawRow/", 8)
	assert_eq(row.choice().get_popup().theme_type_variation, &"CardMenuPopup")

func test_the_conversation_keeps_its_scenes_look() -> void:
	var r := _root()
	_start(r)
	r._switch_to(GameShell.State.CONVERSATION)
	await wait_process_frames(3)
	_assert_scene_holds(r.current_screen, "res://scenes/screens/conversation.tscn")

func test_the_title_keeps_its_scenes_look() -> void:
	var r := _root()
	await wait_process_frames(2)
	assert_true(r.current_screen is MainMenu)
	_assert_scene_holds(r.current_screen, "res://scenes/screens/main_menu.tscn")
	# the rows GameRoot hands in wear the scene's word look, not the pause menu's
	var dev := (r.current_screen as MainMenu).row("DevMode")
	assert_eq(dev.theme_type_variation, &"TitleNav")
	assert_false(dev.has_theme_font_override("font"), "the theme kind's face, not command_button's")

## The council column opening moves only the map's right edge, to the gap
## the scene gives short of the column, and closing puts it back.
func test_the_council_column_opens_by_the_scenes_gap() -> void:
	var r := _root()
	_start(r)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	var court: CourtScreen = r.current_screen
	var map: Control = court.get_node("%MapPanel")
	var closed := map.offset_right
	court.enter_council()
	await wait_process_frames(1)
	assert_eq(map.offset_right, (court.get_node("%SidePanel") as Control).offset_left - court.council_gap)
	court.leave_council()
	await wait_process_frames(1)
	assert_eq(map.offset_right, closed)

## Two screens share the report's paper look but each draws its own height.
func test_each_screen_has_its_own_report_paper() -> void:
	var r := _root()
	_start(r)
	r._switch_to(GameShell.State.COURT)
	var a := (r.current_screen.get_node("%LogPanel") as Control).get_theme_stylebox("panel")
	var b: Control = load("res://scenes/screens/conversation.tscn").instantiate()
	add_child_autofree(b)
	var c := (b.get_node("%MinisterPanel") as Control).get_theme_stylebox("panel")
	assert_true(a is PaperStyle and c is PaperStyle)
	assert_ne(a, c, "local to each scene, so fit_report on one never moves the other")

func test_the_battle_encounter_keeps_its_scenes_look() -> void:
	var path := "res://scenes/panels/battle_encounter_panel.tscn"
	var panel: BattleEncounterPanel = load(path).instantiate()
	add_child_autofree(panel)
	panel.show_decision({"token": "1:encounter:1"}, "the field")
	_assert_scene_holds(panel, path, "", 14)

func test_the_battle_command_keeps_its_scenes_look() -> void:
	var path := "res://scenes/panels/battle_panel.tscn"
	var panel: BattlePanel = load(path).instantiate()
	add_child_autofree(panel)
	panel.show_view({})
	_assert_scene_holds(panel, path, "", 14)

func test_the_battle_orders_keep_their_scenes_look() -> void:
	var path := "res://scenes/panels/battle_order_panel.tscn"
	var panel: BattleOrderPanel = load(path).instantiate()
	add_child_autofree(panel)
	panel.show_battle({"id": 1, "place": "the ford", "action": "hold", "agreements": "", "warrants": [], "orders": [{"id": "hold",
		"label": "Hold", "regiment": "own", "reason": "", "courier_gold": 0, "filing_gold": 0, "reserved_gold": 0,
		"cooldown_days": 0, "effects_text": "", "local": true}]})
	_assert_scene_holds(panel, path, "", 14)

func _root() -> GameRoot:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	return r

func _start(_r: GameRoot) -> void:
	session.run(&"start_campaign", [42])
	session.run(&"next_tick")
	if session.kernel.state.pending_event != null:
		session.run(&"apply_event_choice", [session.kernel.state.pending_event.choices[0].choice_id])

func test_prisoner_report_and_read_only_dossier_keep_their_scenes_look() -> void:
	for name: String in ["prisoner_panel", "battle_report_panel", "character_dossier"]:
		var path := "res://scenes/panels/" + name + ".tscn"
		var panel: Control = load(path).instantiate()
		add_child_autofree(panel)
		_assert_scene_holds(panel, path, "", 14 if name == "battle_report_panel" else 20)

## Every look property `scene_path` declares, compared with the live `screen`.
## `prefix` is where the scene stands in CODE_OWNED's paths.
func _assert_scene_holds(screen: Node, scene_path: String, prefix := "", at_least := 20) -> void:
	var state := (load(scene_path) as PackedScene).get_state()
	var checked := 0
	for i in state.get_node_count():
		var rel := String(state.get_node_path(i)).trim_prefix(".").trim_prefix("/")
		var node := screen if rel == "" else screen.get_node_or_null(rel)
		if node == null:
			continue
		var owned: Array = CODE_OWNED.get(prefix + rel, [])
		if owned.has("*"):
			continue
		for j in state.get_node_property_count(i):
			var prop := String(state.get_node_property_name(i, j))
			if not _is_look(prop) or owned.has(prop):
				continue
			var want: Variant = state.get_node_property_value(i, j)
			var got: Variant = node.get(prop)
			checked += 1
			assert_true(_same(want, got), "%s %s: the scene says %s, the game drew %s — set in code?" % [
				scene_path.get_file(), (prefix + rel if rel != "" else "(root)") + "." + prop, want, got])
	assert_gt(checked, at_least, scene_path + ": the guard compared the scene's look")

func _is_look(prop: String) -> bool:
	if LOOK_NAMES.has(prop):
		return true
	for p: String in LOOK_PREFIXES:
		if prop.begins_with(p):
			return true
	return false

## Equal, or the same look resource: a resource local to the scene is the
## scene's own copy, of the same script.
func _same(want: Variant, got: Variant) -> bool:
	if want is Resource and got is Resource:
		if want == got:
			return true
		var w := want as Resource
		var g := got as Resource
		return w.resource_local_to_scene and w.get_class() == g.get_class() and w.get_script() == g.get_script()
	if want is float or got is float:
		return is_equal_approx(float(want), float(got))
	return want == got

## The body of `fname` in GDScript `src`: from its line to the next line that
## starts at column 0 (the next function or var).
func _function_body(src: String, fname: String) -> String:
	var start := src.find("\nfunc %s(" % fname)
	if start < 0:
		return ""
	var lines := src.substr(start + 1).split("\n")
	var out := PackedStringArray([lines[0]])
	for k in range(1, lines.size()):
		var line := lines[k]
		if line != "" and not line.begins_with("\t") and not line.begins_with(" "):
			break
		out.append(line)
	return "\n".join(out)
