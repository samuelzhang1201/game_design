extends GutTest
## Map3DLocomotionPolicy: each arm's locomotion policy row as the 3D map
## reads it.

const SuiteData := preload("res://tests/suite_data.gd")
const PHASE := 25.0 / 28.0  ## a sample MARCH phase for the hand cases (not any arm's)


func test_admitted_phase_hand_cases() -> void:
	assert_eq(Map3DLocomotionPolicy.admitted_phase([[PHASE], [PHASE], [PHASE]]), PHASE)
	assert_eq(Map3DLocomotionPolicy.admitted_phase(["*", [0.5], "*"]), 0.5)
	assert_eq(Map3DLocomotionPolicy.admitted_phase([[0.1], [0.2], "*"]), -1.0)
	assert_eq(Map3DLocomotionPolicy.admitted_phase(["*", "*", "*"]), 0.0)
	for bad: Variant in [null, "", 5, "x"]:
		assert_eq(Map3DLocomotionPolicy.admitted_phase([bad, [PHASE], [PHASE]]), -1.0, "malformed %s is no wildcard" % str(bad))


func test_every_installed_arm_has_a_policy() -> void:
	var repo := SuiteData.repo()
	for arm: String in ["infantry", "archers", "cavalry", "artillery", "royal", "axemen", "heavy_infantry", "militia"]:
		var gait := Map3DLocomotionPolicy.policy(repo, arm)
		assert_false(gait.has("error"), "%s: %s" % [arm, gait.get("error", "")])


func test_a_missing_or_broken_policy_row_is_refused() -> void:
	var repo := SuiteData.repo()
	assert_true(Map3DLocomotionPolicy.policy(repo, "no_such_arm").has("error"))
	var raw: Dictionary = (repo.unit_footprints["infantry"].locomotion as Dictionary).duplicate(true)
	var stops: Array = raw["march_stop_phases"]
	raw.erase("march_stop_phases")
	repo.unit_footprints["infantry"].locomotion = raw
	assert_string_contains(String(Map3DLocomotionPolicy.policy(repo, "infantry").get("error", "")), "lacks march_stop_phases")
	raw = raw.duplicate(true)
	raw["march_stop_phases"] = stops   # the row's own, so only the provider is wrong
	raw["provider"] = "res://tests/fixtures/missing.gd"
	repo.unit_footprints["infantry"].locomotion = raw
	assert_string_contains(String(Map3DLocomotionPolicy.policy(repo, "infantry").get("error", "")), "no turn -> pose provider")
	raw = raw.duplicate(true)
	raw["provider"] = "res://scripts/map3d/map3d_foot_pivot.gd"
	raw["plan"] = "res://tests/fixtures/missing.json"
	repo.unit_footprints["infantry"].locomotion = raw
	assert_string_contains(String(Map3DLocomotionPolicy.policy(repo, "infantry").get("error", "")), "no pivot plan")
