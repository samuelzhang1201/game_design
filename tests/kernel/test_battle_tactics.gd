extends GutTest
## A unit's tactic: the two tables, what a pair of tactics makes of two units' strength, the
## commander's own pick and how far his hint is to be trusted.
const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


func test_every_row_of_the_tables_is_whole() -> void:
	for tactic: String in repo.battle_tactics:
		var row := repo.battle_tactics[tactic]
		assert_has([BattleTactics.FOOT, BattleTactics.HORSE, BattleTactics.ARCHERS], row.arm, tactic)
		assert_has(["attack", "hold"], row.stance, tactic)
		assert_true(row.flanked_permille in range(1, 1000), tactic + " fights worse when struck on the flank")
		for foe: String in row.against:
			assert_has(repo.battle_tactics, foe)
			assert_ne(foe, tactic, "no tactic has an edge over itself")
	assert_eq(BattleTactics.of_arm(repo, "guns"), [] as Array[String], "guns have no choice")


func test_strength_is_attack_by_matchup_by_defence() -> void:
	var advance := repo.battle_tactics["advance"]
	advance.attack_permille = 1200
	advance.defence_permille = 900
	advance.against["turtle"] = 800
	assert_eq(BattleTactics.strength_permille(repo, "advance", "turtle"), 864)
	assert_eq(BattleTactics.strength_permille(repo, "advance", ""), 1080, "a foe with no tactic changes nothing")
	assert_eq(BattleTactics.strength_permille(repo, "", "turtle"), 1000, "nor does a unit with none")
	assert_eq(BattleTactics.strength_permille(repo, "charge", "turtle", false), 1000, "horse that do not ride stand at 1000")


func test_a_ride_waits_for_its_side_and_its_rest() -> void:
	assert_false(BattleTactics.acts(repo, "raid_rear", false, 0, 5), "no side open")
	assert_true(BattleTactics.acts(repo, "raid_rear", true, 0, 5))
	assert_true(BattleTactics.acts(repo, "charge", false, 0, 5), "a charge goes straight on")
	var rested := BattleTactics.ready_after(repo, "charge", 5)
	assert_false(BattleTactics.acts(repo, "charge", false, rested, 6), "it regroups the day after")
	assert_true(BattleTactics.acts(repo, "charge", false, rested, 7))
	assert_true(BattleTactics.acts(repo, "advance", false, 9, 5), "foot wait for nothing")


func test_flanked_a_turtle_suffers_most_and_no_tactic_as_before() -> void:
	assert_eq(BattleTactics.flanked_permille(repo, ""), int(repo.bal("battle_flanked_permille")))
	assert_lt(BattleTactics.flanked_permille(repo, "turtle"), BattleTactics.flanked_permille(repo, "advance"))
	assert_lt(BattleTactics.flanked_permille(repo, "advance"), BattleTactics.flanked_permille(repo, "guard_flanks"))


func test_the_panel_names_what_each_tactic_beats_and_what_beats_it() -> void:
	for tactic: String in repo.battle_tactics:
		var named := BattleTactics.edges(repo, tactic)
		assert_false((named["strong"] as Array).is_empty(), "%s beats something" % tactic)
		assert_false((named["weak"] as Array).is_empty(), "%s has something to fear" % tactic)


func test_a_commander_picks_by_his_boldness_and_his_orders() -> void:
	var foot: Array[String] = [BattleTactics.FOOT]
	var none: Array[String] = []
	var offered := BattleTactics.of_arm(repo, BattleTactics.FOOT)
	assert_eq(BattleTactics.choose(repo, none, foot, 50, "attack"), "", "guns have nothing to pick from")
	assert_eq(BattleTactics.choose(repo, offered, none, 100, "attack"), "advance", "a bold man told to attack")
	assert_eq(BattleTactics.choose(repo, offered, none, 0, "hold"), "turtle", "a timid one told to hold")
	assert_eq(BattleTactics.choose(repo, BattleTactics.of_arm(repo, BattleTactics.HORSE, false), foot, 50, "attack"), "charge", "with no side open")


func test_the_hint_is_right_between_half_and_most_of_the_time() -> void:
	assert_eq(BattleTactics.hint_permille(repo, 50, false), 667)
	assert_eq(BattleTactics.hint_permille(repo, 0, false), 500)
	assert_eq(BattleTactics.hint_permille(repo, 100, true), 850)
	assert_gt(BattleTactics.hint_permille(repo, 50, true), 667, "spies help")
	assert_eq([0, 50, 100].map(func(martial: int) -> int: return BattleTactics.hint_sureness(repo, martial)), [0, 1, 2])


func test_a_wrong_hint_names_another_tactic_of_that_arm() -> void:
	assert_eq(BattleTactics.hinted(repo, "charge", true, true, 7), "charge")
	for pick: int in 6:
		assert_has(["raid_rear", "strike_flank"], BattleTactics.hinted(repo, "charge", true, false, pick))
	assert_eq(BattleTactics.hinted(repo, "charge", false, false, 3), "charge", "no other could be used")

