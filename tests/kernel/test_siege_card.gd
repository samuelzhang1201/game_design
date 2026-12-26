extends GutTest
const CrownSiege := preload("res://tests/crown_siege.gd")
## What a besieged town's card says of its siege (MapCards.burg_card).

const SAID: Array[String] = ["besieged_by", "siege_days", "siege_ways", "siege_walls", "siege_ladders"]

var siege: CrownSiege


func before_each() -> void:
	siege = CrownSiege.new("walls")


func _said() -> Array:
	var card := MapCards.burg_card(siege.repo, siege.state, siege.town)
	return SAID.filter(func(code: String) -> bool: return card.fact(code) != null)


func test_a_town_at_peace_says_nothing_of_a_siege() -> void:
	assert_eq(_said(), [])


func test_the_town_the_king_besieges_says_how_it_stands() -> void:
	siege.besiege([siege.near])
	siege.until_open()
	assert_eq(_said(), SAID.slice(0, 4), "no ladders begun")
	var id := Siege.of_town(siege.state, siege.town)
	Siege.edit_of(siege.state, id).set_ladders(750)
	var card := MapCards.burg_card(siege.repo, siege.state, siege.town)
	assert_eq(card.fact("besieged_by").text, Msg.make("siege.royal_army"))
	assert_eq(card.fact("siege_walls").text, Msg.make("siege.walls.whole"))
	assert_eq(card.fact("siege_ladders").text, Msg.make("card.siege.ladders", {"percent": 50}))
	Siege.edit_of(siege.state, id).set_ladders(1500)
	assert_eq(MapCards.burg_card(siege.repo, siege.state, siege.town).fact("siege_ladders").text, Msg.make("card.siege.ladders_ready"))


func test_a_siege_between_other_realms_is_not_told() -> void:
	siege.besiege([siege.near])
	siege.until_open()
	var others := siege.repo.kingdoms.keys().filter(func(realm: String) -> bool:
		return realm != siege.repo.resolve_realm("player_realm") and realm != siege.repo.resolve_realm("raider_realm"))
	Siege.edit_of(siege.state, Siege.of_town(siege.state, siege.town)).attacker = others[0]
	assert_eq(_said(), [])
