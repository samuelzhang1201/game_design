extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Every rider courier_art.csv names is a real model that gallops and idles
## (spec 2026-09-28-courier-art §2–3), within the game budget.


func test_every_courier_model_gallops_and_idles() -> void:
	var repo := SuiteData.repo()
	for kind: String in repo.courier_art:
		var path := GameArt.path(GameArt.COURIER_MODELS, kind)
		assert_true(ResourceLoader.exists(path), path)
		var node := (load(path) as PackedScene).instantiate()
		autofree(node)
		var anim := Map3DUnits.find_anim(node)
		assert_not_null(anim, path)
		assert_ne(Map3DAnimator.clip_named(anim, "GALLOP"), "", path)
		assert_ne(Map3DAnimator.clip_named(anim, "IDLE"), "", path)
		assert_gt(float((repo.courier_art[kind] as Dictionary).get("stride_m", "0")), 0.0, kind)


## The gallop covers the ground he crosses however fast the clock runs: every gait has the one ceiling,
## balance's map3d_unit_anim_max, and the courier layer keeps none of its own.
func test_a_couriers_hooves_keep_the_ground() -> void:
	var repo := SuiteData.repo()
	for kind: String in repo.courier_art:
		var stride := float((repo.courier_art[kind] as Dictionary)["stride_m"])
		var speed := stride * 12.0  # model metres a second: 12 loops of a one-second clip
		assert_almost_eq(Map3DUnitRig.march_rate(repo, speed, 1.0, 1.0, stride), 12.0, 1e-3, kind)
	var couriers := Map3DLayerCouriers.new()
	autofree(couriers)
	assert_false("anim_max" in couriers, "a ceiling of his own lets him slide")


func test_the_courier_models_are_within_budget() -> void:
	var info: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://assets/3D/units/units3d.json"))
	assert_between(int(info["courier"]["tris"]), 15000, 20000, "courier")
	# an 18k rider on the cavalry's light horse (9.6k): one spy rides at a time, never a regiment of them
	assert_between(int(info["spy"]["tris"]), 15000, 28000, "spy")
