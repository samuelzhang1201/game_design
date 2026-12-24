extends GutTest
## CourtWords says who answers a typed order, and with what words.

const SuiteData := preload("res://tests/suite_data.gd")

func test_the_reply_is_named_from_the_speaker_id() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var id: String = state.characters.keys()[0]
	var said := CourtWords.said_by(state, id, "Aye.")
	assert_eq(said.speaker, (state.characters[id] as Character).display_name)
	assert_eq(said.text, "Aye.")
	var absent := CourtWords.nobody_here(repo, state)
	assert_eq(absent.speaker, "herald", "only the absent were named: the herald answers")
	assert_true(Msg.is_message(absent.text), "in a line of the table, worded again in another language")
	assert_ne(Words.text(repo, state, absent.text), "")


## The model writes in the language the player reads: the typed
## order's prompt names the current locale's language for its narrative and
## reasons, and keeps the codes as given.
func test_the_order_prompt_asks_for_the_current_language() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var id: String = state.characters.keys()[0]
	TranslationServer.set_locale("en")
	assert_string_contains(PromptBuilder.language_line(), "in English")
	var prompts := PromptBuilder.order_prompts("How is the army?", id, state, repo)
	assert_string_contains(String(prompts["system"]), PromptBuilder.language_line())
