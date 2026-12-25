extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The axemen: shock foot that break shield walls and gates and
## fold under horse. Hand sums from its rows.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


func test_axe_base_is_its_matchup_mean() -> void:
	# ((1300+1000)/2 + (1100+900)/2 + (900+700)/2 + (1200+900)/2 + (1000+1000)/2 + (1100+900)/2
	# + (1300+1100)/2) / 7
	# = (1150 + 1000 + 800 + 1050 + 1000 + 1000 + 1200) / 7 = 7200 / 7 = 1028 (whole; the last term is its
	# militia row)
	assert_eq(ArmyPower.arm_base(repo, "", "axemen", 0), 1028)


func test_infantry_base_counts_its_axe_row() -> void:
	# (1000 + 950 + 1250 + 1000 + (1000+800)/2 + (900+900)/2 + (1200+1100)/2) / 7 = 7150 / 7 = 1021 (whole)
	# (the last terms are its heavy-infantry row and its militia row)
	assert_eq(ArmyPower.arm_base(repo, "", "infantry", 0), 1021)


func test_axe_forest_and_jungle() -> void:
	assert_eq(ArmyTerrain.terrain_factor(repo, "forest", "axemen", "attack", ""), 1150)
	assert_eq(ArmyTerrain.terrain_factor(repo, "jungle", "axemen", "defend", ""), 1000)


func test_axe_walls_defence() -> void:
	# plains has no axemen row (1000), so the walls' row for the holder stands alone, and axes gain less by it than foot
	var walls := int(repo.army_town_defence["walls|axemen"]["defend"])
	assert_eq(ArmyTerrain.terrain_factor(repo, "plains", "axemen", "defend", "walls"), walls)
	assert_between(walls, 1001, int(repo.army_town_defence["walls|infantry"]["defend"]) - 1)


func test_axe_recruits_in_three_days() -> void:
	assert_eq(repo.arm_rules["axemen"].hire.build_days, 3)
	assert_eq(repo.arm_rules["axemen"].hire.equipment_gold, 1)


func test_every_land_arm_has_its_rows() -> void:
	for arm: String in repo.arms:
		if repo.arms[arm].type == "naval":
			continue
		var rule := repo.arm_rules[arm]
		assert_gt(rule.km_per_day, 0, arm + " army_speed")
		assert_gt(rule.scout_km, 0, arm + " army_scouting")
		assert_gt(rule.clear_m, 0, arm + " army_clearance")
		assert_true(repo.unit_footprints.has(arm), arm + " unit_footprints")
		assert_not_null(rule.split, arm + " army_split")
		assert_true(repo.army_art.has(arm), arm + " army_art")


func test_axe_has_its_own_figure_and_stand_in_art() -> void:
	# The hand-axe soldier is installed; until the painting, the war room's piece and the
	# sounds exist, those are the infantry's.
	assert_eq(GameArt.path(GameArt.ARMY_MODELS, "axemen"), "res://scenes/models/units/axemen.tscn")
	for table: String in [GameArt.ARMY_PAINTINGS, GameArt.WAR_PIECES,
			GameArt.UNIT_SOUNDS, GameArt.UNIT_SETTLE_SOUNDS]:
		assert_ne(GameArt.path(table, "infantry"), "", table + " has infantry")
		assert_eq(GameArt.path(table, "axemen"), GameArt.path(table, "infantry"), table)
