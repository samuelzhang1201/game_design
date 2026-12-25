extends GutTest
## Map3DLocomotionPolicy: each arm's locomotion policy row as the 3D map
## reads it.

const SuiteData := preload("res://tests/suite_data.gd")
const PHASE := 25.0 / 28.0  ## a sample MARCH phase for the hand cases (not any arm's)


func _gait(start: Array[float], stop: Array[float], hold: Array[float]) -> ArmGait:
	return SuiteData.filled(ArmGait.new(), {"march_start_phases": start, "march_stop_phases": stop, "hold_phases": hold})


func test_admitted_phase_hand_cases() -> void:
	assert_eq(Map3DLocomotionPolicy.admitted_phase(_gait([PHASE], [PHASE], [PHASE])), PHASE)
	assert_eq(Map3DLocomotionPolicy.admitted_phase(_gait([0.1, 0.5], [0.5, 0.2], [0.5])), 0.5)
	assert_eq(Map3DLocomotionPolicy.admitted_phase(_gait([0.1], [0.2], [0.1])), -1.0)
	assert_eq(Map3DLocomotionPolicy.admitted_phase(_gait([], [], [])), -1.0)
	assert_eq(Map3DLocomotionPolicy.admitted_phase(_gait([1.5], [1.5], [1.5])), -1.0, "past the clip's end")


func test_every_installed_arm_has_a_policy() -> void:
	var repo := SuiteData.repo()
	for arm: String in ["infantry", "archers", "cavalry", "artillery", "royal", "axemen", "heavy_infantry", "militia"]:
		var gait := Map3DLocomotionPolicy.policy(repo, arm)
		assert_eq(gait.error, "", arm)


func test_a_missing_or_broken_policy_row_is_refused() -> void:
	var repo := SuiteData.repo()
	assert_ne(Map3DLocomotionPolicy.policy(repo, "no_such_arm").error, "")
	var stops := repo.arm_gaits["infantry"].march_stop_phases
	var none: Array[float] = []
	_change(repo, {"march_stop_phases": none})
	assert_string_contains(Map3DLocomotionPolicy.policy(repo, "infantry").error, "no MARCH phase")
	_change(repo, {"march_stop_phases": stops, "provider": "res://tests/fixtures/missing.gd"})
	assert_string_contains(Map3DLocomotionPolicy.policy(repo, "infantry").error, "no turn -> pose provider")
	_change(repo, {"provider": "res://scripts/map3d/map3d_foot_pivot.gd", "plan": "res://tests/fixtures/missing.json"})
	assert_string_contains(Map3DLocomotionPolicy.policy(repo, "infantry").error, "no pivot plan")


## The infantry's row, another object with `fields` changed.
func _change(repo: DataRepository, fields: Dictionary) -> void:
	var was := repo.arm_gaits["infantry"]
	var now: ArmGait = _gait(was.march_start_phases, was.march_stop_phases, was.hold_phases)
	repo.arm_gaits["infantry"] = SuiteData.filled(now, {"arm": was.arm, "hold_clip": was.hold_clip, "provider": was.provider,
		"plan": was.plan}.merged(fields, true))
