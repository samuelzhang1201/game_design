extends GutTest
## CardArt finds a card's art from the keys the engine's card carries (step 11:
## the engine makes no art path).

const SuiteData := preload("res://tests/suite_data.gd")

func test_a_courier_wears_his_kinds_painting_or_the_foul_weather_one() -> void:
	var own := GameArt.path(GameArt.COURIER_PAINTINGS, "ordinary")
	var foul := GameArt.path(GameArt.COURIER_PAINTINGS, "foul")
	assert_ne(own, "")
	assert_ne(foul, "")
	assert_eq(CardArt.courier_painting("ordinary", false), own)
	assert_eq(CardArt.courier_painting("ordinary", true), foul)
	assert_eq(CardArt.painting({"kind": "courier", "courier_kind": "ordinary", "foul_weather": true}), foul)


func test_an_army_card_wears_its_pieces_painting() -> void:
	var repo := SuiteData.repo()
	for piece: String in repo.army_art:
		assert_eq(CardArt.painting({"kind": "army", "piece": piece}),
			GameArt.path(GameArt.ARMY_PAINTINGS, piece), piece)
	assert_eq(CardArt.painting({"kind": "army", "piece": ""}), "", "a ghost with no piece")


func test_a_manor_card_wears_its_estates_painting() -> void:
	assert_eq(CardArt.painting({"kind": "manor", "estate": ""}), "")
	var some := ""
	for key: String in GameArt.table(GameArt.ESTATE_PAINTINGS).art:
		some = key
		break
	if some != "":
		assert_eq(CardArt.painting({"kind": "manor", "estate": some}), GameArt.path(GameArt.ESTATE_PAINTINGS, some))


func test_a_card_of_another_kind_has_no_painting() -> void:
	assert_eq(CardArt.painting({"kind": "province", "code": "x"}), "")
