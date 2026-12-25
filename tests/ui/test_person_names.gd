extends SessionTest
## A person's name stays in Latin letters in every language; a title or an
## epithet in it reads in the player's (GLOSSARY_ZH.md). The authored names are
## mirrored (data/words/words.csv) and a screen words a person from their id.

const SuiteData := preload("res://tests/suite_data.gd")

## What an authored name carries besides the name itself.
const TITLE := "^(King|Queen|Princess|Duke|Lady|Lord|Captain|Warchief|Envoy|Emperor|Master|Guildmaster|Ser|Dame|Father) | (of|the) "

var zh: Translation


func before_all() -> void:
	zh = load("res://locale/zh.po")


func before_each() -> void:
	session.run(&"start_campaign", [42])


func after_each() -> void:
	TranslationServer.set_locale("en")


func _name(id: String) -> String:
	return Words.person_name(session.kernel.data, session.kernel.state, id)


func _authored() -> Array:
	return session.kernel.data.founding + session.kernel.data.roles


func test_in_english_every_name_reads_as_authored() -> void:
	TranslationServer.set_locale("en")
	var wrong: Array = []
	for row: Dictionary in _authored():
		if _name(String(row["id"])) != String(row["display_name"]):
			wrong.append(row["id"])
	assert_eq(wrong, [])


## Every titled name has its Chinese line, with no English title left in it.
func test_in_chinese_a_title_reads_in_chinese() -> void:
	TranslationServer.set_locale("zh")
	var title := RegEx.create_from_string(TITLE)
	var chinese := RegEx.create_from_string("\\p{Han}")
	var titled := 0
	var english: Array = []
	for row: Dictionary in _authored():
		if title.search(String(row["display_name"])) == null:
			continue
		titled += 1
		var said := _name(String(row["id"]))
		if title.search(said) != null or chinese.search(said) == null:
			english.append(said)
	assert_gt(titled, 400, "the roster's knights and the court")
	assert_eq(english, [])


func test_the_glossary_s_words_are_used_and_a_realm_is_named() -> void:
	TranslationServer.set_locale("zh")
	var raider := session.kernel.data.realm_label(session.kernel.data.resolve_realm("raider_realm"))
	assert_eq(_name("char_king_osric"), "%s的战争首领 Osric" % raider)
	assert_eq(_name("char_captain_hale"), "Hale Fenwick 队长")
	assert_eq(_name("char_marshal"), "Harrow 的 Brandt 爵士")


## The same name through a message, as the kernel's payloads and lines name people.
func test_a_message_names_a_person_in_the_current_language() -> void:
	TranslationServer.set_locale("zh")
	var data := session.kernel.data
	var state := session.kernel.state
	assert_eq(Words.text(data, state, Msg.person("char_lord_edgar")), "Edgar Harrow 勋爵")
	assert_eq(Words.text(data, state, Msg.person("nobody")), "nobody", "an id nothing holds is shown")


## A name the state holds that the data did not author (an older save's) is its own.
func test_a_name_that_is_not_the_authored_one_is_shown_as_it_stands() -> void:
	TranslationServer.set_locale("zh")
	session.fixture(func(s: GameState) -> void: s.characters["char_captain_hale"].display_name = "Captain Hale")
	assert_eq(_name("char_captain_hale"), "Captain Hale")


func test_the_country_card_names_its_court_in_chinese() -> void:
	TranslationServer.set_locale("zh")
	var panel := CountryPanel.create()
	add_child_autofree(panel)
	panel.show_country(session.kernel.data.resolve_realm("raider_realm"))
	await wait_process_frames(1)
	var court: Array = panel.rows().get_children().map(func(l: Label) -> String: return l.text) \
		.filter(func(t: String) -> bool: return t.contains("战争首领"))
	assert_eq(court.size(), 1, "the court's line names the warchief")
	assert_false(String(court[0] if not court.is_empty() else "").contains("Warchief"))
