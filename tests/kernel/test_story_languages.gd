extends GutTest
## A language's prose (game_story/<lang>/…, I18N.md §4 "Prose") mirrors its English
## story documents: only ids the English document has, each scene and title
## filling the same {…} placeholders; and the game reads it in that language.

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


func after_each() -> void:
	TranslationServer.set_locale("en")


func _slots(text: String) -> Array:
	var out: Array = RegEx.create_from_string("\\{([a-z_]+)\\}").search_all(text).map(
		func(m: RegExMatch) -> String: return m.get_string(1))
	out.sort()
	return out


func test_every_language_mirrors_the_english_documents() -> void:
	var english := {"scenes": StorySource.load_all_scenes(), "titles": StorySource.load_all_titles()}
	var offences: Array = []
	var langs: Array = GameSettings.languages().filter(func(l: String) -> bool: return l != "en")
	assert_gt(langs.size(), 0, "a language has prose")
	for lang: String in langs:
		assert_true(DirAccess.dir_exists_absolute(StorySource.locale_root(lang)), "%s has prose" % lang)
		var root := StorySource.locale_root(lang)
		for kind: String in ["scenes", "titles"]:
			var held: Dictionary = StorySource.load_all_scenes(root) if kind == "scenes" else StorySource.load_all_titles(root)
			for id: String in held:
				if not (english[kind] as Dictionary).has(id):
					offences.append("%s %s %s: no such English entry" % [lang, kind, id])
				elif _slots(String(held[id])) != _slots(String(english[kind][id])):
					offences.append("%s %s %s: placeholders differ" % [lang, kind, id])
	assert_eq(offences, [], "a language's story entry mirrors an English one")


func test_an_event_reads_in_the_chosen_language_and_falls_back() -> void:
	TranslationServer.set_locale("zh")
	assert_string_contains(Words.story_scene(repo, "ev_01"), "农夫")
	assert_string_contains(Words.story_title(repo, "ev_01"), "鹅")
	assert_eq(Words.text(repo, null, StorySource.title_of(repo, "ev_01", "")), Words.story_title(repo, "ev_01"))
	TranslationServer.set_locale("xx")
	assert_eq(Words.story_scene(repo, "ev_02"), String(repo.event_scenes["ev_02"]), "a language with no prose reads in English")
	TranslationServer.set_locale("en")
	assert_eq(Words.story_scene(repo, "ev_01"), String(repo.event_scenes["ev_01"]))
	assert_eq(StorySource.title_of(repo, "no_such_event", "fallback"), "fallback")
	assert_eq(StorySource.scene_of(repo, "no_such_event"), "")
