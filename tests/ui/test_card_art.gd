extends GutTest
## CardArt finds a card's art from the keys the kernel's card carries
## (the kernel makes no art path).

const SuiteData := preload("res://tests/suite_data.gd")

func test_a_courier_wears_his_kinds_painting_or_the_foul_weather_one() -> void:
	var own := GameArt.path(GameArt.COURIER_PAINTINGS, "ordinary")
	var foul := GameArt.path(GameArt.COURIER_PAINTINGS, "foul")
	assert_ne(own, "")
	assert_ne(foul, "")
	assert_eq(CardArt.courier_painting("ordinary", false), own)
	assert_eq(CardArt.courier_painting("ordinary", true), foul)
	var rider := FactCard.Rider.new("courier", "", "", "", "")
	rider.courier_kind = "ordinary"
	rider.foul_weather = true
	assert_eq(CardArt.painting(rider), foul)


func test_an_army_card_wears_its_pieces_painting() -> void:
	var repo := SuiteData.repo()
	for piece: String in repo.army_art:
		assert_eq(CardArt.painting(_army(piece)),
			GameArt.path(GameArt.ARMY_PAINTINGS, piece), piece)
	assert_eq(CardArt.painting(_army("")), "", "a ghost with no piece")


func test_a_manor_card_wears_its_estates_painting() -> void:
	assert_eq(CardArt.painting(_manor("")), "")
	var some := ""
	for key: String in GameArt.table(GameArt.ESTATE_PAINTINGS).art:
		some = key
		break
	if some != "":
		assert_eq(CardArt.painting(_manor(some)), GameArt.path(GameArt.ESTATE_PAINTINGS, some))


func test_a_card_of_another_kind_has_no_painting() -> void:
	assert_eq(CardArt.painting(FactCard.Land.new("province", "x", "", "", "")), "")


func _army(piece: String) -> FactCard:
	var card := FactCard.Army.new("army", "", "", "", "")
	card.piece = piece
	return card


func _manor(estate: String) -> FactCard:
	var card := FactCard.Manor.new("manor", "", "", "", "")
	card.estate = estate
	return card
