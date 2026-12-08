extends GutTest
## CourtSpeech: who hears the ruler and who answers, chosen by the engine
## before any model call (moved out of the old Game autoload, ARCHITECTURE_CHANGES step 12).

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository
var state: GameState


func before_each() -> void:
	repo = SuiteData.repo()
	state = SuiteData.campaign(repo, 42)


func test_whole_words_only() -> void:
	assert_true(CourtSpeech.mentions("how is the port?", "port"))
	assert_false(CourtSpeech.mentions("this is important", "port"))
	assert_true(CourtSpeech.mentions("port", "port"))
	assert_false(CourtSpeech.mentions("ports_", "port"))


func test_the_one_faced_answers_first() -> void:
	var present: Array = state.council.values().filter(func(id: Variant) -> bool: return String(id) != "")
	assert_gt(present.size(), 1, "a council to choose from")
	var faced := String(present[1])
	assert_eq(CourtSpeech.speaker_for(repo, state, "anything at all", faced, present), faced)
	assert_eq(CourtSpeech.speaker_for(repo, state, "anything", "not_here", []), "", "nobody present: the herald")


func test_the_chancellor_answers_when_nothing_else_picks() -> void:
	var chancellor := String(state.council.get("chancellor", ""))
	if chancellor == "":
		pending("no chancellor seated in this campaign")
		return
	assert_eq(CourtSpeech.speaker_for(repo, state, "zzzz", "", [chancellor]), chancellor)


func test_addressing_only_the_absent() -> void:
	var ids: Array = state.characters.keys().filter(func(id: Variant) -> bool: return String(id) != "you")
	assert_gt(ids.size(), 1)
	var a := String(ids[0])
	var b := String(ids[1])
	assert_true(CourtSpeech.addressed_absent(state, {"addressed": [a]}, [b]))
	assert_false(CourtSpeech.addressed_absent(state, {"addressed": [a]}, [a, b]))
	assert_false(CourtSpeech.addressed_absent(state, {"addressed": []}, [b]), "nobody named")


func test_words_heard_are_remembered_by_every_listener() -> void:
	var ids: Array = state.characters.keys().filter(func(id: Variant) -> bool: return String(id) != "you")
	var heard: Array = [String(ids[0]), String(ids[1])]
	assert_true(CourtSpeech.hear(repo, state, "you", "Raise the levy.", heard))
	for id: String in heard:
		assert_eq(String((state.agent_memory[id] as Array).back()["text"]), "Raise the levy.")
	assert_false(CourtSpeech.hear(repo, state, "", "a herald's note", heard), "the herald is not remembered")
