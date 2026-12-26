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


## The card of every star and of every thread, the home province opened: no English word is
## left but the names, and the code of the step a thing not yet built waits for.
func test_no_card_holds_an_english_word() -> void:
	var g := Ledger.galaxy(data, s, {MapManors.home_province(data, s): true})
	var names := PackNames.of(data, s)
	for row in data.ledger_types:
		names.append(row.milestone.to_lower())
	for row in data.ledger_links:
		names.append(row.milestone.to_lower())
	names = names.filter(func(n: String) -> bool: return n != "")
	names.sort_custom(func(a: String, b: String) -> bool: return a.length() > b.length())
	var latin := RegEx.create_from_string("[a-z]{2,}")
	var found := {}
	var read := func(card: LineCard) -> void:
		for line: String in [Words.text(data, s, card.title)] + Array(Words.each(data, s, card.lines)):
			var rest := line.to_lower()
			for n: String in names:
				rest = rest.replace(n, "")
			if latin.search(rest) != null:
				found[line] = true
	for star in g.stars:
		read.call(LedgerCards.entry(data, s, star.id, g))
	for link in g.links:
		read.call(LedgerCards.thread_entry(data, s, link))
	assert_gt(g.links.size(), 0, "the picture has threads")
	assert_eq(found.keys(), [], "English on a Chinese card")
