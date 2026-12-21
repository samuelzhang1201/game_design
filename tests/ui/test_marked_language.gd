extends SessionTest
## No screen writes English of its own (I18N.md §8): the game is shown in a
## language whose every line is the English one between ⟦ and ⟧, and what a
## screen shows outside the marks is a name of the map pack's, a figure, or an
## offence. It catches a word a screen glues to a line, which the source scans
## (test_message_guard) see only when it is two words long.

const BattleScenario := preload("res://tests/fixtures/battle_scenario.gd")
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
## The session's data before a test swapped it, put back after.
var _original_data: DataRepository


func before_each() -> void:
	_marked = Translation.new()
	_marked.locale = MARKED
	var english: Translation = load("res://locale/en.po")
	for key: StringName in english.get_message_list():
		if String(key) == "":
			continue
		var one := String(english.get_message(key))
		var other := String(english.get_plural_message(key, key, 2))
		if other != "" and other != one:
			_marked.add_plural_message(key, PackedStringArray([_mark(one), _mark(other)]))
		else:
			_marked.add_message(key, _mark(one))
	TranslationServer.add_translation(_marked)
	TranslationServer.set_locale(MARKED)
	session.run(&"start_campaign", [42])
	_names = _pack_names()
	_story = []
	var data := session.kernel.data
	for rows: Dictionary in [data.event_titles, data.event_scenes]:
		for id: String in rows:
			_story.append(data.fill_realms(String(rows[id])).to_lower().strip_edges())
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


static func _mark(line: String) -> String:
	return "⟦" + line + "⟧"


## Every name that reads the same in every language, longest first, lower case.
func _pack_names() -> Array:
	var out := {}
	var repo := session.kernel.data
	for rows: Dictionary in [repo.kingdoms, repo.provinces, repo.burgs, repo.manors, repo.rivers, repo.routes, repo.markers,
			repo.world_table("society", "cultures"), repo.world_table("society", "religions"), repo.world_table("society", "zones"),
			session.kernel.state.army_roster]:
		for row: Dictionary in rows.values():
			for col: String in ["label", "full_name"]:
				out[String(row.get(col, "")).to_lower()] = true
	for family: String in repo.house_bindings.values():
		out[family.to_lower()] = true
	for c: Character in session.kernel.state.characters.values():
		out[c.display_name.to_lower()] = true
		out[c.family_name.to_lower()] = true
	out.erase("")
	var names := out.keys()
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	return names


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


## The texts under `root` (a control's, a 3D label's) and the strings drawn since the last
## call (DrawText) with a word outside the marks: "<node>: <text>", "drawn: <text>".
func _offences(root: Node) -> Array:
	var word := RegEx.create_from_string("[a-z]{3,}")
	var out := {}
	for n: Node in root.find_children("*", "Control", true, false):
		if not (n as Control).is_visible_in_tree():
			continue
		var shown: Array = [(n as Control).tooltip_text]
		if n is RichTextLabel:
			shown.append((n as RichTextLabel).get_parsed_text())
		elif "text" in n:
			shown.append(str(n.get("text")))
		if n is OptionButton:
			for i in (n as OptionButton).item_count:
				shown.append((n as OptionButton).get_item_text(i))
		for text: String in shown:
			if word.search(_unmarked(text)) != null:
				out["%s: %s" % [n.name, text.left(160)]] = true
	for n: Node in root.find_children("*", "Label3D", true, false):
		if (n as Label3D).is_visible_in_tree() and word.search(_unmarked((n as Label3D).text)) != null:
			out["%s: %s" % [n.name, (n as Label3D).text.left(160)]] = true
	_drawn += DrawText.heard.size()
	for text: String in DrawText.heard:
		if word.search(_unmarked(text)) != null:
			out["drawn: %s" % text.left(160)] = true
	DrawText.heard.clear()
	return out.keys()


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
	for code: String in state.regiments:
		p.show_entry({"title": "", "lines": [], "ask": "", "obj": {"kind": "army", "code": code}})
		await wait_process_frames(1)
		found.append_array(_offences(p))
		break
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
	_names = _pack_names()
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
