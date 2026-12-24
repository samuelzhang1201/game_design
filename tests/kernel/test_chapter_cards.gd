extends GutTest
## The chapter's full-screen cards (ChapterCards, data/story/chapter_cards.csv): when each is
## due, and that it is due once. tests/ui/test_chapter_card.gd shows them.
const SuiteData := preload("res://tests/suite_data.gd")

const BROTHER := "half_brother"
const PICTURE := "events/illustrations/c0_01.png"
const ENDINGS: Array[String] = ["just", "compromise", "iron", "winter"]

var data: DataRepository
var s: GameState


func before_each() -> void:
	data = SuiteData.repo()
	for row: Dictionary in data.chapter_cards:
		row["picture"] = PICTURE
	s = SuiteData.campaign(data, 42)


func __due() -> String:
	return String(ChapterCards.due(data, s).get("card_id", ""))


func __flag(name: String) -> void:
	(s.event_state["flags"] as Array).append(name)


func test_the_title_is_due_as_the_reign_begins_and_once() -> void:
	assert_eq(__due(), "title")
	assert_true(ChapterCards.mark_seen(data, s, "title"))
	assert_eq(__due(), "")
	assert_false(ChapterCards.mark_seen(data, s, "title"), "it was seen already")


func test_a_reign_under_way_does_not_open_with_the_title() -> void:
	s.tick = 2
	assert_eq(__due(), "")


func test_every_ending_of_act_one_has_its_line() -> void:
	ChapterCards.mark_seen(data, s, "title")
	var begun := s
	var lines := {}
	for ending in ENDINGS:
		s = begun.copy()
		s.tick = 12
		assert_eq(__due(), "", "the act has not ended")
		__flag("c0_end_" + ending)
		var row := ChapterCards.due(data, s)
		assert_eq([row.get("card_id"), row.get("variant")], ["act1", ending])
		lines[row.get("line")] = true
		ChapterCards.mark_seen(data, s, "act1")
		assert_eq(__due(), "", ending)
	assert_eq(lines.size(), ENDINGS.size(), "each says its own")


## C0-20 opens Act II, and each of its answers founds the Duke's party.
func test_act_one_does_not_close_once_act_two_is_under_way() -> void:
	s.tick = 13
	__flag("c0_end_iron")
	assert_eq(__due(), "act1", "the ending was answered late")
	FactionSystem.found(data, s, BROTHER, "grumbling", 60, [])
	assert_eq(__due(), "")


func test_a_save_keeps_what_was_seen() -> void:
	s = GameState.from_dict(s.to_dict())
	assert_eq(__due(), "title", "saved under the card")
	ChapterCards.mark_seen(data, s, "title")
	s = GameState.from_dict(s.to_dict())
	assert_eq(__due(), "", "saved after it")


func test_a_card_without_a_picture_is_never_due() -> void:
	for row: Dictionary in data.chapter_cards:
		row["picture"] = ""
	assert_eq(__due(), "")


func test_a_card_the_table_lacks_is_not_marked() -> void:
	var flags: Array = (s.event_state["flags"] as Array).duplicate()
	assert_false(ChapterCards.mark_seen(data, s, "no_such_card"))
	assert_eq(s.event_state["flags"], flags)


func test_the_table_stands() -> void:
	var fresh := SuiteData.repo()
	assert_gt(fresh.chapter_cards.size(), 0)
	for row: Dictionary in fresh.chapter_cards:
		assert_ne(String(row["title"]), "", str(row))
		assert_ne(String(row["line"]), "", str(row))
		TriggerDsl.evaluate(String(row["requires"]), s, fresh)
		if row["picture"] != "":
			assert_true(ResourceLoader.exists("res://assets/2D/" + String(row["picture"])), str(row))
