extends SessionTest
## No screen writes English of its own (I18N.md §8): the game is shown in a
## language whose every line is the English one between ⟦ and ⟧, and what a
## screen shows outside the marks is a name of the map pack's, a figure, or an
## offence. It catches a word a screen glues to a line, which the source scans
## (test_message_guard) see only when it is two words long.

const MARKED := "qq"
## Words a screen shows as they are, each with its reason.
const AS_THEY_ARE := {
	"FPS": "the counter's unit, the same in every language",
	"CLAUDE": "the game's own name, on the title",
}

var _marked: Translation
var _names: Array = []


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


func after_each() -> void:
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
	for name: String in _names:
		left = left.replace(name, "")
	for word: String in AS_THEY_ARE:
		left = left.replace(word.to_lower(), "")
	return left


## The texts under `root` (a control's, a 3D label's) with a word outside the marks: "<node>: <text>".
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
	return out.keys()


func _panel() -> MapDetailPanel:
	var p := MapDetailPanel.create()
	add_child_autofree(p)
	SceneWords.apply(p)
	p.ask_enabled = true
	return p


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
	r.reword_all()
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
	r.reword_all()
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
	assert_eq(found, [], "a room's and a panel's words are lines of the table")


## Each offence on its own line, so a long list reads whole.
func _print(found: Array) -> void:
	for o: String in found:
		print("OFFENCE ", o)
