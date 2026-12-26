extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## LedgerSearch:
## stars and folded instances found by label, case-insensitively.

var repo: DataRepository
var state: GameState
var picture: LedgerPicture


func before_all() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)
	picture = Ledger.galaxy(repo, state, {})


func _a_province() -> LedgerPicture.Star:
	for n in picture.stars:
		if n.type == "province":
			return n
	return null


func test_a_star_is_found_by_its_label_in_any_case() -> void:
	var idx := LedgerSearch.index(repo, state, picture)
	var p := _a_province()
	assert_not_null(p)
	for text: String in [String(p.label).to_upper(), String(p.label).to_lower()]:
		var found := LedgerSearch.matches(idx, text, 8)
		assert_false(found.is_empty(), text)
		assert_eq(String(found[0]["id"]), p.id, "the star itself first: " + text)
		assert_eq(String(found[0]["kind"]), "province")
		assert_eq(String(found[0]["fold"]), "", "a drawn star needs nothing opened")


func test_a_folded_manor_is_found_with_its_province() -> void:
	var folded: Dictionary = picture.folded
	var manor := ""
	for id: String in folded:
		if id.begins_with("manor:"):
			manor = id
			break
	assert_ne(manor, "", "the galaxy folds manors")
	var idx := LedgerSearch.index(repo, state, picture)
	var label := Words.text(repo, state, LedgerResolvers.label_of(repo, state, manor))
	var hit: Array = idx.filter(func(e: Dictionary) -> bool: return String(e["id"]) == manor)
	assert_eq(hit.size(), 1)
	assert_eq(String(hit[0]["fold"]), String(folded[manor]), "it names the province to open")
	assert_eq(String(hit[0]["label"]), label)
	assert_eq(String(hit[0]["kind"]), "manor")


## Each kind the list writes is Chinese in the Chinese game: a type's own star, a thing not
## yet built, and every instance by its type's name.
func test_the_kinds_are_in_the_players_language() -> void:
	var locale := TranslationServer.get_locale()
	assert_eq(LedgerSearch.kind_of(repo, "type:gold"), "pool")
	assert_eq(LedgerSearch.kind_of(repo, "type:faction"), "planned")
	TranslationServer.set_locale("zh")
	var latin := RegEx.create_from_string("[A-Za-z]")
	var english := {}
	for e: Dictionary in LedgerSearch.index(repo, state, picture):
		if latin.search(String(e["kind"])) != null:
			english[e["kind"]] = e["id"]
	var gold := LedgerSearch.kind_of(repo, "type:gold")
	var faction := LedgerSearch.kind_of(repo, "type:faction")
	TranslationServer.set_locale(locale)
	assert_eq(english, {}, "English kinds in the Chinese list")
	assert_eq([gold, faction], ["储备", "尚未建成"])


func test_a_prefix_ranks_before_a_substring_and_the_limit_holds() -> void:
	var idx := [
		{"id": "b", "label": "Old Walbover", "low": "old walbover", "kind": "x", "fold": ""},
		{"id": "c", "label": "Sowalb", "low": "sowalb", "kind": "x", "fold": ""},
		{"id": "a", "label": "Walbover", "low": "walbover", "kind": "x", "fold": "province:p"},
		{"id": "d", "label": "Walden", "low": "walden", "kind": "x", "fold": ""}]
	var found := LedgerSearch.matches(idx, "WALB", 8)
	assert_eq(found.map(func(e: Dictionary) -> String: return String(e["id"])), ["a", "b", "c"])
	assert_eq(LedgerSearch.matches(idx, "wal", 2).size(), 2, "at most the limit")
	assert_eq(LedgerSearch.matches(idx, "   ", 8), [], "blank finds nothing")
