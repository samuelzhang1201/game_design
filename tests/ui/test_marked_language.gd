extends SessionTest
## No screen writes English of its own (I18N.md §8): the game is shown in a
## language whose every line is the English one between ⟦ and ⟧, and what a
## screen shows outside the marks is a name of the map pack's, a figure, or an
## offence. What fills a line's placeholder stands outside the marks too, so a code
## or an English word handed as a param is seen inside a sentence. It catches a word a screen glues to a line, which the source scans
## (test_message_guard) see only when it is two words long.

const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")
const PackNames := preload("res://tests/pack_names.gd")
const SuiteData := preload("res://tests/suite_data.gd")
const MARKED := "qq"
## Words a screen shows as they are, each with its reason.
const AS_THEY_ARE := {
	"FPS": "the counter's unit, the same in every language",
	"CLAUDE": "the game's own name, on the title",
}

var _marked: Translation
var _names: Array = []
## The story's titles and scenes, lower case: prose of its own documents per language
## (I18N.md §4, "Prose"; test_story_languages), shown whole or typed out in part.
var _story: Array = []
## How many drawn strings the guard has read, so a run that drew nothing shows.
var _drawn := 0
## What _offence_in said of each text it has read in this test: the same words stand on
## many screens, and a text is held against every name of the pack.
var _read := {}
## The session's data before a test swapped it, put back after.
var _original_data: DataRepository


func before_all() -> void:
	_marked = Translation.new()
	_marked.locale = MARKED
	var english: Translation = load("res://locale/en.po")
	# Godot reports an error when a message without a plural is asked for one: ask those that have it
	var plurals := {}
	for hit: RegExMatch in RegEx.create_from_string("msgid \"([^\"]+)\"\\nmsgid_plural").search_all(FileAccess.get_file_as_string("res://locale/en.po")):
		plurals[hit.get_string(1)] = true
	assert_gt(plurals.size(), 0, "the table's plurals are found")
	for key: StringName in english.get_message_list():
		if String(key) == "":
			continue
		var one := String(english.get_message(key))
		if plurals.has(String(key)):
			_marked.add_plural_message(key, PackedStringArray([_mark(one), _mark(String(english.get_plural_message(key, key, 2)))]))
		else:
			_marked.add_message(key, _mark(one))


func before_each() -> void:
	TranslationServer.add_translation(_marked)
	TranslationServer.set_locale(MARKED)
	session.run(&"start_campaign", [42])
	_names = PackNames.of(session.kernel.data, session.kernel.state)
	_read = {}
	_story = []
	var data := session.kernel.data
	for rows: Dictionary in [data.event_titles, data.event_scenes]:
		for id: String in rows:
			_story.append(data.fill_realms(String(rows[id])).to_lower().strip_edges())
	for page: Dictionary in OpeningNarration.segments(data):
		_story.append(String(page["text"]).to_lower().strip_edges())
	DrawText.heard.clear()
	DrawText.listening = true


func after_each() -> void:
	if _original_data != null:
		session.run(&"restart")
		session.use_data(_original_data)
		_original_data = null
	DrawText.listening = false
	DrawText.heard.clear()
	TranslationServer.set_locale("en")
	TranslationServer.remove_translation(_marked)


## `line` in the marked language: its own words marked, each placeholder left between
## the marks, so that what fills it must be marked itself, or be a name or a figure.
static func _mark(line: String) -> String:
	return "⟦" + RegEx.create_from_string("\\{\\w+\\}").sub(line, "⟧$0⟦", true) + "⟧"


## What is left of `text` once the marked lines and the names are taken out.
func _unmarked(text: String) -> String:
	var inner := RegEx.create_from_string("⟦[^⟦⟧]*⟧")
	var left := RegEx.create_from_string("\\[/?[a-z]+[^\\]]*\\]").sub(text, "", true)
	while inner.search(left) != null:
		left = inner.sub(left, "", true)
	left = left.to_lower()
	var said := left.strip_edges()
	# the story's own prose: whole, typed out so far, or a title past its drop capital
	if said != "" and _story.any(func(s: String) -> bool: return s.begins_with(said) or (said.length() >= 12 and s.contains(said))):
		return ""
	for name: String in _names:
		left = left.replace(name, "")
	for word: String in AS_THEY_ARE:
		left = left.replace(word.to_lower(), "")
	return left


## The first word of `text` outside the marks, "" when there is none.
func _offence_in(text: String) -> String:
	if not _read.has(text):
		var hit := RegEx.create_from_string("[a-z]{3,}").search(_unmarked(text))
		_read[text] = "" if hit == null else hit.get_string()
	return _read[text]


## The texts under `root` (a control's, a 3D label's) and the strings drawn since the last
## call (DrawText) with a word outside the marks, and that word: "<node>, <word>: <text>",
## "drawn, <word>: <text>".
func _offences(root: Node) -> Array:
	var out := {}
	for n: Node in root.find_children("*", "Control", true, false):
		if not (n as Control).is_visible_in_tree():
			continue
		var shown: Array = [(n as Control).tooltip_text]
		if n is RichTextLabel:
			shown.append((n as RichTextLabel).get_parsed_text())
		elif n.name == "NameRest":   # the sheet's name line, its first letter in a label of its own
			shown.append((n.get_node("%NameInitial") as Label).text + (n as Label).text)
		elif "text" in n:
			shown.append(str(n.get("text")))
		if n is OptionButton:
			for i in (n as OptionButton).item_count:
				shown.append((n as OptionButton).get_item_text(i))
		for text: String in shown:
			if _offence_in(text) != "":
				out["%s, %s: %s" % [n.name, _offence_in(text), text.left(160)]] = true
	for n: Node in root.find_children("*", "Label3D", true, false):
		var said := (n as Label3D).text
		if (n as Label3D).is_visible_in_tree() and _offence_in(said) != "":
			out["%s, %s: %s" % [n.name, _offence_in(said), said.left(160)]] = true
	_drawn += DrawText.heard.size()
	for text: String in DrawText.heard:
		if _offence_in(text) != "":
			out["drawn, %s: %s" % [_offence_in(text), text.left(160)]] = true
	DrawText.heard.clear()
	return out.keys()


## The first land regiment of the player's realm, by code.
func _land_regiment() -> String:
	var repo := session.kernel.data
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), session.kernel.state):
		if String(r.get("is_naval", "0")) != "1":
			return String(r["regiment_code"])
	return ""


## `code` put on a march eastward (a fixture's write).
func _sent_east(s: GameState, code: String) -> void:
	var repo := session.kernel.data
	ArmyRoute.set_march(repo, s, code, ArmyRoute.position_of(repo, s, Units.row(repo, code, s)) + Vector2(30, 0))


func _panel() -> MapDetailPanel:
	var p := MapDetailPanel.create()
	add_child_autofree(p)
	SceneWords.apply(p)
	p.ask_enabled = true
	return p


## A language change reaches a node that writes its own words through Godot's
## NOTIFICATION_TRANSLATION_CHANGED: setting the locale is enough, nothing calls
## its reword() by name.
func test_setting_the_locale_rewords_a_node_with_words_of_its_own() -> void:
	TranslationServer.set_locale("en")
	var icon := ResourceIcon.create("treasury")
	add_child_autofree(icon)
	await wait_process_frames(1)
	var english := icon.tooltip_text
	TranslationServer.set_locale(MARKED)
	assert_ne(icon.tooltip_text, english, "the tooltip follows the locale")
	assert_eq(icon.tooltip_text, ResourceIcon.tooltip_of("treasury"), "in the new language")


func test_the_cards_write_no_english_of_their_own() -> void:
	var repo := session.kernel.data
	var state := session.kernel.state
	var p := _panel()
	await wait_process_frames(1)
	var found: Array = []
	var mine := repo.resolve_realm("player_realm")
	var foreign := ""
	for code: String in repo.provinces:
		if foreign == "" and String(repo.provinces[code]["kingdom_code"]) != mine:
			foreign = code
	for code: String in [MapManors.home_province(repo, state), foreign]:
		p.show_province(code)
		await wait_process_frames(1)
		found.append_array(_offences(p))
		var cells := MapManors.manors_of_province(repo, code, state)
		for cell: int in [cells[0], cells[cells.size() - 1]]:
			p.show_manor(cell)
			await wait_process_frames(1)
			found.append_array(_offences(p))
	for realm: String in [mine, String(repo.provinces[foreign]["kingdom_code"])]:
		p.show_card(MapCards.burg_card(repo, state, String(repo.kingdoms[realm]["capital_burg"])))
		await wait_process_frames(1)
		found.append_array(_offences(p))
	var code := _land_regiment()
	for marching: bool in [false, true]:   # its march's tooltip is another line on the road
		if marching:
			session.fixture(_sent_east.bind(code))
		p.show_target(MapTarget.regiment(code))
		await wait_process_frames(1)
		found.append_array(_offences(p))
	_print(found)
	assert_eq(found, [], "a card's words are lines of the table")


func test_the_screens_write_no_english_of_their_own() -> void:
	session.run(&"next_tick")
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	# the root applies the saved language as it starts: the marked one again
	TranslationServer.set_locale(MARKED)
	await wait_process_frames(1)
	var found: Array = _offences(r)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	found.append_array(_offences(r))
	for tab: String in ["MANORS", "FAMILIES", "LAWS", "RELIGION", "MISSIVE"]:
		r.bottom_bar().button(tab).pressed.emit()
		await wait_process_frames(2)
		found.append_array(_offences(r).map(func(o: String) -> String: return tab + " / " + o))
	_print(found)
	assert_eq(found, [], "a screen's words are lines of the table")


func test_the_rooms_and_panels_write_no_english_of_their_own() -> void:
	session.run(&"next_tick")
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	TranslationServer.set_locale(MARKED)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	var found: Array = []
	var opens := {"WAR ROOM": r.tools.toggle_war_room, "LEDGER": r.tools.toggle_ledger, "PRISONERS": r.battles.open_prisoners,
		"REPORTS": r.battles.open_reports, "RECRUIT": r.open_recruitment, "PAUSE": r.toggle_pause_menu}
	for name: String in opens:
		(opens[name] as Callable).call()
		await wait_process_frames(3)
		found.append_array(_offences(r).map(func(o: String) -> String: return name + " / " + o))
		(opens[name] as Callable).call() if name in ["WAR ROOM", "LEDGER", "PAUSE"] else null
		await wait_process_frames(2)
	_print(found)
	assert_gt(_drawn, 0, "the guard reads the rooms' drawn text (DrawText)")
	assert_eq(found, [], "a room's and a panel's words are lines of the table")


## A language chosen in the pause menu while a screen stands open under it: every word on the
## screen follows, as if it had been opened in that language.
func test_an_open_screen_follows_a_change_of_language() -> void:
	TranslationServer.set_locale("en")
	session.run(&"next_tick")
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	var found: Array = []
	var tab := func(name: String) -> void: r.bottom_bar().button(name).pressed.emit()
	var letter: Dictionary = session.kernel.state.missives[0]
	var card := r.reign_screen().detail_panel()
	var cell := int(MapManors.manors_of_province(session.kernel.data, MapManors.home_province(session.kernel.data, session.kernel.state), session.kernel.state)[0])
	var opens := {"COURT": func() -> void: pass,
		"PROVINCE": func() -> void: card.show_province(MapManors.home_province(session.kernel.data, session.kernel.state)),
		"MANOR": func() -> void: card.show_manor(cell),
		"HOUSE": func() -> void: card.show_house(String(session.kernel.data.house_bindings.values()[0])),
		"REGIMENT": func() -> void: card.show_target(MapTarget.regiment(_land_regiment())),
		"MANORS": tab.bind("MANORS"), "FAMILIES": tab.bind("FAMILIES"),
		"LAWS": tab.bind("LAWS"), "RELIGION": tab.bind("RELIGION"), "MISSIVE": tab.bind("MISSIVE"),
		"LETTER": func() -> void: r.missive_screen().select(int(letter["id"])),
		"SPY REPORT": func() -> void: (r.find_child("MissiveReportPopup", true, false) as MissiveReportPopup).open(letter),
		"WAR ROOM": r.tools.toggle_war_room, "FOLIO": func() -> void: r.war_room_screen().view().piece_selected.emit(_land_regiment()),
		"FOLIO HELD UP": func() -> void: (r.war_room_screen().get_node("%Folio") as WarFolioPanel).set_full(true),
		"LEDGER": r.tools.toggle_ledger, "PRISONERS": r.battles.open_prisoners,
		"REPORTS": r.battles.open_reports, "RECRUIT": r.open_recruitment}
	for name: String in opens:
		TranslationServer.set_locale("en")
		(opens[name] as Callable).call()
		await wait_process_frames(3)
		DrawText.heard.clear()
		TranslationServer.set_locale(MARKED)
		await wait_process_frames(3)
		DrawText.heard.clear()   # what was drawn before the change was heard
		found.append_array(_offences(r).map(func(o: String) -> String: return name + " / " + o))
	_print(found)
	assert_eq(found, [], "nothing stays in the language it was opened in")


## The same for what a reign says: the stage with each kind of beat, its move list, and the
## news bar with its log open. A story's own prose has no marked document: its pages are
## test_conversation_scene's, in Chinese.
func test_an_open_stage_and_news_log_follow_a_change_of_language() -> void:
	TranslationServer.set_locale("en")
	for i in 60:
		if not session.kernel.state.pending_event.is_empty():
			break
		session.run(&"next_tick")
	var data := session.kernel.data
	var state := session.kernel.state
	assert_false(state.pending_event.is_empty(), "an event waits within two months")
	var report := TickReport.new()
	report.concerns = [{"seat": "marshal", "metric": "grain", "told": "grain", "value": 40, "severity": 0.5}]
	report.suggestions = [{"seat": "marshal", "request": ActionRequest.make("LEVY_RAISE"), "pitch_key": "raise_levies",
		"tradeoff": Msg.make("order.tradeoff.raise_levies"), "source": "concern"}]
	var matters: Array = ConversationBeats.build(report, state, data).filter(func(b: Dictionary) -> bool:
		return String(b["kind"]) == "minister")
	assert_eq(matters.size(), 1, "the marshal speaks, with an option to offer")
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	r._switch_to(GameShell.State.CONVERSATION)
	var stage := r.current_screen as ConversationScene
	var play := func(beats: Array) -> void: stage.start(beats, report)
	var headlines := [Msg.make("ui.shell.drafts_kept"), Msg.make("ui.shell.month_closes", {"crown_signed": 12, "lord_signed": -3}),
		Msg.make("ui.map.army.awaits_orders", {"regiment": _land_regiment()})]
	var opens := {"EVENT": play.bind([{"kind": "event", "portrait_id": "round_table", "speaker": "council",
			"event": state.pending_event.duplicate(true)}]), "RECORD AND PLACE": stage.enter_council,
		"NARRATION": play.bind(OpeningNarration.beats(data)), "MINISTER": play.bind([matters[0]]),
		"MOVE LIST": stage._open_move_popup, "PERSON": stage.show_person_card.bind(true),
		"SUMMARY": play.bind([{"kind": "summary", "portrait_id": "round_table", "speaker": "council"}]),
		"NEWS LOG": func() -> void:
			for m: Dictionary in headlines:
				session.publish_news(m)
			r.news_ticker().show_history(true)}
	var found: Array = []
	for name: String in opens:
		TranslationServer.set_locale("en")
		(opens[name] as Callable).call()
		await wait_seconds(1.5 if name in ["EVENT", "MINISTER"] else 0.1)   # the options come one by one
		TranslationServer.set_locale(MARKED)
		await wait_process_frames(3)
		DrawText.heard.clear()   # what was drawn before the change was heard
		found.append_array(_offences(r).map(func(o: String) -> String: return name + " / " + o))
	_print(found)
	assert_eq(found, [], "nothing stays in the language it was opened in")


## A regiment's folio over the war room: docked, then the whole book held up, whose
## formation diagram draws its own word.
func test_the_folio_writes_no_english_of_its_own() -> void:
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	TranslationServer.set_locale(MARKED)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	r.tools.toggle_war_room()
	await wait_process_frames(3)
	_offences(r)  # the room is test_the_rooms_and_panels_write_no_english_of_their_own's
	var screen := r.war_room_screen()
	var folio := screen.get_node("%Folio") as WarFolioPanel
	screen.view().piece_selected.emit(_land_regiment())
	await wait_process_frames(3)
	assert_true(folio.visible, "the piece's book opens")
	var found: Array = _offences(r).map(func(o: String) -> String: return "DOCKED / " + o)
	folio.set_full(true)
	await wait_process_frames(3)
	assert_true(DrawText.heard.keys().any(func(t: String) -> bool: return t.contains("▲")), "the formation diagram is drawn")
	found.append_array(_offences(r).map(func(o: String) -> String: return "HELD UP / " + o))
	_print(found)
	assert_eq(found, [], "the folio's words are lines of the table")
	TranslationServer.set_locale("en")
	await wait_process_frames(2)
	assert_true(DrawText.heard.keys().any(func(t: String) -> bool: return t.contains("▲") and not t.contains("⟦")),
		"the diagram is drawn again in the language chosen")


## The windows the rooms leave shut: an event in the audience window, a man's record,
## the missive board over the war room and a battle's panel.
func test_the_windows_write_no_english_of_their_own() -> void:
	for i in 60:
		if not session.kernel.state.pending_event.is_empty() and not session.kernel.state.missives.is_empty():
			break
		session.run(&"next_tick")
	assert_false(session.kernel.state.pending_event.is_empty(), "an event waits within two months")
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	TranslationServer.set_locale(MARKED)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	_offences(r)  # the court is test_the_screens_write_no_english_of_their_own's
	var found: Array = []
	r.audience_with(ConversationBeats.event_presenter(session.kernel.state, session.kernel.data))
	await wait_process_frames(3)
	found.append_array(_offences(r).map(func(o: String) -> String: return "EVENT / " + o))
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	_offences(r)
	r.battles.open_character_record(String(session.kernel.state.characters.keys()[0]))
	await wait_process_frames(3)
	found.append_array(_offences(r).map(func(o: String) -> String: return "RECORD / " + o))
	r.battles.dossier.hide()
	if not session.kernel.state.missives.is_empty():
		r.tools.toggle_war_room()
		await wait_process_frames(2)
		_offences(r)
		r.tools.open_missive_over_war_room(int(session.kernel.state.missives[0]["id"]))
		await wait_process_frames(3)
		found.append_array(_offences(r).map(func(o: String) -> String: return "MISSIVE OVER WAR ROOM / " + o))
	_print(found)
	assert_eq(found, [], "a window's words are lines of the table")


func test_a_battle_writes_no_english_of_its_own() -> void:
	_original_data = session.kernel.data
	session.run(&"restart")
	session.use_data(SuiteData.open_country(SuiteData.repo()))  # the encounter needs open ground
	session.kernel.data.balance["map3d_default"] = 0.0
	session.run(&"adopt_state", [BattleScenario.contact(session.kernel.data, 10)])
	session.fixture(func(s: GameState) -> void: SuiteData.summoned(session.kernel.data, s))
	_names = PackNames.of(session.kernel.data, session.kernel.state)
	_read = {}
	var r: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(r)
	await wait_process_frames(2)
	TranslationServer.set_locale(MARKED)
	r._switch_to(GameShell.State.COURT)
	r.current_screen.enter_court(null)
	await wait_process_frames(2)
	_offences(r)
	var found: Array = []
	session.clock.set_speed(1)
	r._process(8.0)  # the day runs into the contact: the encounter's choice comes up
	await wait_process_frames(3)
	var pending: Dictionary = session.kernel.state.day_resolution.get("pending_decision", {})
	assert_false(pending.is_empty(), "the fixture meets the enemy")
	found.append_array(_offences(r).map(func(o: String) -> String: return "ENCOUNTER / " + o))
	if not pending.is_empty():
		session.run(&"resolve_battle_decision", [String(pending["token"]), "continue"])
	r._process(8.0)
	await wait_process_frames(2)
	_offences(r)
	var view: Dictionary = session.kernel.query(&"battle_view")
	assert_false((view["battles"] as Array).is_empty(), "the fixture fights a battle")
	if not (view["battles"] as Array).is_empty():
		r.battles.open_for(String(view["battles"][0]["units"][0]["code"]))
		await wait_process_frames(3)
		found.append_array(_offences(r).map(func(o: String) -> String: return "BATTLE / " + o))
	_print(found)
	assert_eq(found, [], "a battle's words are lines of the table")


## Each offence on its own line, so a long list reads whole.
func _print(found: Array) -> void:
	for o: String in found:
		print("OFFENCE ", o)
