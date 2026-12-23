extends GutTest
## CourtWords names the speaker and writes the herald's lines for the raw
## answer Session.submit_free_text gives (no wording in the kernel).

const SuiteData := preload("res://tests/suite_data.gd")

func test_a_kernel_refusal_is_a_code_the_screens_word() -> void:
	assert_eq(Words.text(null, null, CourtWords.error_of({"refusal": "prompt_cap", "error": ""})),
		"the council will hear no more orders this month")
	assert_eq(CourtWords.error_of({"error": "no such order"}), "no such order",
		"a refusal without a code keeps the validator's reason")

func test_the_reply_is_named_from_the_speaker_id() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var id: String = state.characters.keys()[0]
	var said := CourtWords.reply(repo, state, {"speaker_id": id, "text": "Aye.", "absent": false})
	assert_eq(said["speaker"], (state.characters[id] as Character).display_name)
	assert_eq(said["text"], "Aye.")
	var absent := CourtWords.reply(repo, state, {"speaker_id": "", "text": "", "absent": true})
	assert_eq(absent["speaker"], "herald", "only the absent were named: the herald answers")
	assert_true(Msg.is_message(absent["text"]), "in a line of the table, worded again in another language")
	assert_ne(Words.text(repo, state, absent["text"]), "")


## The model writes in the language the player reads: the typed
## order's prompt names the current locale's language for its narrative and
## reasons, and keeps the codes as given.
func test_the_order_prompt_asks_for_the_current_language() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 7)
	var id: String = state.characters.keys()[0]
	assert_eq(TranslationServer.get_locale(), "en")
	assert_string_contains(PromptBuilder.language_line(), "in English")
	var prompts := PromptBuilder.order_prompts("How is the army?", id, TickReport.new(), state, repo)
	assert_string_contains(String(prompts["system"]), PromptBuilder.language_line())
