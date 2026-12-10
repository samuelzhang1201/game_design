extends GutTest
## CourtWords names the speaker and writes the herald's lines for the raw
## answer Session.submit_free_text gives (step 12: no wording in the kernel).

const SuiteData := preload("res://tests/suite_data.gd")

func test_a_kernel_refusal_is_a_code_the_screens_word() -> void:
	assert_eq(CourtWords.error_of({"refusal": "prompt_cap", "error": ""}),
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
	assert_ne(String(absent["text"]), "")
