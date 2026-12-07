extends GutTest
## OrderWords turns a message (Msg: {key, params}) into the player's words
## through the current language's table (docs/design/I18N.md). The engine
## hands over keys and ids; the words, and the names of the ids, are chosen
## here, at display time, in the language of the moment.

const SuiteData := preload("res://tests/suite_data.gd")
const EN := "res://locale/en.po"

var repo: DataRepository
var state: GameState
var zh: Translation


func before_all() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 7)


func after_each() -> void:
	if zh != null:
		TranslationServer.remove_translation(zh)
		zh = null
	TranslationServer.set_locale("en")


func _mine() -> String:
	for code: String in state.regiments:
		return code
	return ""


func test_a_legal_order_says_nothing() -> void:
	assert_eq(OrderWords.text(repo, state, Msg.ok()), "")
	assert_false(OrderWords.refuses(Msg.ok()))
	assert_true(OrderWords.refuses(Msg.make("order.refused.off_map")))


func test_a_key_is_looked_up_and_its_params_filled() -> void:
	assert_eq(OrderWords.text(repo, state, Msg.make("order.refused.no_gold", {"action": "LEVY_RAISE", "gold": 12})),
		"Cannot afford LEVY_RAISE (needs 12 gold)")


func test_an_id_is_named_when_it_is_shown() -> void:
	var code := _mine()
	var label := String(Units.row(repo, code, state)["label"])
	assert_eq(OrderWords.text(repo, state, Msg.make("order.refused.not_yours", {"regiment": code})),
		label + " is not yours to command")
	var cell: int = repo.manors.keys()[0]
	assert_eq(OrderWords.text(repo, state, Msg.make("order.refused.manor_outside_realm", {"manor": cell})),
		MapManors.label_of(repo, cell) + " lies outside the realm")


func test_a_capitalised_placeholder_opens_the_sentence() -> void:
	assert_eq(OrderWords.text(repo, state, Msg.make("order.refused.audit_no_books", {"flow": "works"})),
		"The building works keeps no books to audit")


func test_a_pool_code_is_worded_through_the_table() -> void:
	assert_eq(OrderWords.text(repo, state, Msg.make("order.refused.goods_stock_low", {"pool": "civil", "have": 5})),
		"The civil stock holds only 5 gold of goods")


## A source not moved to keys yet hands over English: shown as it is, whether
## it comes wrapped (Msg.legacy) or bare (a String in an old save).
func test_legacy_english_is_shown_as_it_is() -> void:
	assert_eq(OrderWords.text(repo, state, Msg.legacy("No place to send it to")), "No place to send it to")
	assert_eq(OrderWords.text(repo, state, "The chancery cannot pay"), "The chancery cannot pay")
	assert_true(OrderWords.refuses("The chancery cannot pay"))
	assert_false(OrderWords.refuses(""))


## The point of the step: the same message reads in whatever language is
## current, names included, with no change to the engine or the state.
func test_the_same_message_reads_in_another_language() -> void:
	zh = Translation.new()
	zh.locale = "zh"
	zh.add_message("order.refused.not_yours", "{regiment}不归你指挥")
	TranslationServer.add_translation(zh)
	TranslationServer.set_locale("zh")
	var code := _mine()
	var m := Msg.make("order.refused.not_yours", {"regiment": code})
	assert_eq(OrderWords.text(repo, state, m), String(Units.row(repo, code, state)["label"]) + "不归你指挥")
	assert_eq(OrderWords.text(repo, state, Msg.make("order.refused.off_map")), "That is off the map",
		"a key the language lacks falls back to English")


## The English table holds exactly the keys the code names: every
## "order.refused.*" literal under scripts/ has a line, and every line is
## named by the code (Msg.LEGACY and the goods pools are the others).
func test_the_english_table_holds_exactly_the_keys_the_code_names() -> void:
	var table: Translation = load(EN)
	assert_not_null(table, EN + " loads")
	var in_table := {}
	for k: StringName in table.get_message_list():
		in_table[String(k)] = true
	var in_code := {Msg.LEGACY: true, "goods.pool.strategic": true, "goods.pool.civil": true}
	var re := RegEx.create_from_string("\"(order\\.refused\\.[a-z_]+)\"")
	for path: String in _scripts("res://scripts"):
		for m: RegExMatch in re.search_all(FileAccess.get_file_as_string(path)):
			in_code[m.get_string(1)] = true
	var missing: Array = in_code.keys().filter(func(k: String) -> bool: return not in_table.has(k))
	var unused: Array = in_table.keys().filter(func(k: String) -> bool: return not in_code.has(k))
	assert_eq(missing, [], "keys the code names that %s lacks" % EN)
	assert_eq(unused, [], "lines of %s no code names" % EN)
	assert_true(ProjectSettings.get_setting("internationalization/locale/translations", PackedStringArray()).has(EN),
		"the project loads the English table")


static func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f: String in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub: String in d.get_directories():
		out.append_array(_scripts(dir + "/" + sub))
	return out
