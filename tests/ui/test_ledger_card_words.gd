extends GutTest
## A LEDGER card reads in the player's language: what one thing does to another is a mirrored
## cell of data/ledger/ledger_link_types.csv (I18N.md §4, "Data"), and the name of the other
## stands where the language puts it.

const SuiteData := preload("res://tests/suite_data.gd")
const PackNames := preload("res://tests/pack_names.gd")

var data: DataRepository
var s: GameState
var __locale := ""


func before_each() -> void:
	data = SuiteData.repo()
	s = SuiteData.campaign(data, 42)
	__locale = TranslationServer.get_locale()
	TranslationServer.set_locale("zh")


func after_each() -> void:
	TranslationServer.set_locale(__locale)


func test_every_link_type_has_its_chinese_words() -> void:
	var table: Translation = load("res://locale/zh.po")
	var missing: Array = []
	for row in data.ledger_links:
		var lines := {"verb": row.verb, "verb_other": row.verb_other}
		if not row.live():
			lines["planned_note"] = row.planned_note
		for column: String in lines:
			assert_ne(lines[column], "", "%s: %s" % [row.link_id, column])
			var key := row.words_key + "." + column
			if String(table.get_message(key)) in ["", key, lines[column]]:
				missing.append(key)
	assert_eq(missing, [], "add the line to locale/zh.po (tools/po_insert.py --po)")


func test_the_name_stands_where_the_language_puts_it() -> void:
	var said := func(type: String) -> String:
		return Words.text(data, s, Ledger.link_row(data, type).does_to("Odo"))
	assert_eq(said.call("rations"), "供养Odo")
	assert_eq(said.call("kin"), "是Odo的亲属")
	TranslationServer.set_locale("en")
	assert_eq(said.call("rations"), "feeds Odo")
	assert_eq(said.call("kin"), "kin of Odo")


## No English word is left on a Chinese card but the names.
func test_no_card_holds_an_english_word() -> void:
	var names := PackNames.of(data, s)
	var latin := RegEx.create_from_string("[a-z]{2,}")
	var found: Array = []
	for line: String in _card_lines():
		var rest := line.to_lower()
		for n: String in names:
			rest = rest.replace(n, "")
		if latin.search(rest) != null:
			found.append(line)
	assert_eq(found, [], "English on a Chinese card")


## The code of the step that builds a thing (`milestone`) is the developers' own.
func test_no_card_carries_a_step_code() -> void:
	var codes := {}
	for row in data.ledger_types:
		codes[row.milestone] = true
	for row in data.ledger_links:
		codes[row.milestone] = true
	codes.erase("")
	assert_gt(codes.size(), 0, "the tables name their steps")
	for locale: String in ["en", "zh"]:
		TranslationServer.set_locale(locale)
		var found := _card_lines().filter(func(line: String) -> bool:
			return codes.keys().any(func(code: String) -> bool: return line.contains(code)))
		assert_eq(found, [], "a step's code on a card (%s)" % locale)


## Every line, once, of the card of every star and of every thread: the home province opened,
## and a workshop in it, which a thread not yet built leads to.
func _card_lines() -> Array:
	var home := MapManors.home_province(data, s)
	ManorBuildings.build(data, s, int(MapManors.manors_of_province(data, home, s)[0]), ManorBuildings.WORKSHOP, "a test workshop")
	var g := Ledger.galaxy(data, s, {home: true})
	assert_true(g.links.any(func(l: LedgerLink) -> bool: return l.planned), "threads not yet built among them")
	var cards: Array[LineCard] = []
	for star in g.stars:
		cards.append(LedgerCards.entry(data, s, star.id, g))
	for link in g.links:
		cards.append(LedgerCards.thread_entry(data, s, link))
	var lines := {}
	for card in cards:
		for line: String in [Words.text(data, s, card.title)] + Array(Words.each(data, s, card.lines)):
			lines[line] = true
	return lines.keys()
