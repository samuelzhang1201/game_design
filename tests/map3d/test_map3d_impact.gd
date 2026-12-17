extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## The impact's pure curves (Map3DImpact; spec 2026-11-21-infantry-melee-scrum-design.md):
## the hit-stop window, hand-computed.


func test_held_is_the_hitstop_window() -> void:
	assert_false(Map3DImpact.held(-0.01, 0.08), "not before contact")
	assert_true(Map3DImpact.held(0.0, 0.08), "from the contact instant")
	assert_true(Map3DImpact.held(0.079, 0.08))
	assert_false(Map3DImpact.held(0.08, 0.08), "over once the hold has passed")


func test_tune_reads_the_keys() -> void:
	var repo := SuiteData.repo()
	repo.balance["map3d_melee_hitstop_s"] = 0.1
	repo.balance["map3d_melee_close_back_s"] = 0.5
	var tune := Map3DImpact.tune_of(repo)
	assert_eq(float(tune["hitstop"]), 0.1)
	assert_eq(float(tune["close_back"]), 0.5)
