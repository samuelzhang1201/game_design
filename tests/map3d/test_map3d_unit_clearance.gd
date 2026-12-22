extends GutTest
## The clearance between land units leaves room for the pieces they are drawn as at the
## opening zoom: a unit's loose crowd (Map3DFormation.crowd) reaches past its arm's clearance
## radius (data/army/army_clearance.csv) by no more than one figure's length, so two units a
## radius sum apart mingle at their edges only; and the camp lattice's pitch holds two of the
## widest radii. A failure reports the numbers; the balance is a design decision, not this
## test's to change.

const SuiteData := preload("res://tests/suite_data.gd")
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


## Each arm's farthest half extent over every unit on the roster drawn as that arm, and one figure's length, at the
## opening reference scale, in pack metres: {arm: [half extent, length]}.
func _half_extents(repo: DataRepository, state: GameState) -> Dictionary:
	var out: Dictionary = {}
	var view_h := 1080.0
	var ref_m := Map3DGeometry.distance_for_bar(repo, WORLD, repo.bal("map3d_zoom_start_scale"), view_h)
	var to_pack_m := float(ArmyRoute.metres_per_pack_px(repo)) / float(WORLD["m_per_px"])
	for code: String in ArmySystem.roster(repo, state):
		var reg := Units.row(repo, code, state)
		var arm := MapRegiments.regiment_arm(repo, reg)
		if Map3DFormation.figure_of(repo, reg) != arm:
			continue  # a royal unit rides whatever its arm, whose radius it has
		var built := Map3DFormation.of_regiment(repo, reg,
			Map3DFormation.figures_of(repo, ArmySystem.fit_count(repo, state, code)), 1.6)
		if built == null:
			continue
		var k := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), view_h, ref_m,
			float(built.build.height_m), built.build.size) * to_pack_m
		var was: Array = out.get(arm, [0.0, 0.0])
		out[arm] = [maxf(was[0], built.build.half_w_m * k), maxf(was[1], 2.0 * maxf(built.build.figure_extent.x, built.build.figure_extent.y) * k)]
		(built.build.node as Node).free()
	return out


func test_each_arms_radius_holds_its_crowd_but_for_a_figure_and_the_pitch_holds_two() -> void:
	var repo := SuiteData.repo()
	var state := SuiteData.campaign(repo, 42)
	var half := _half_extents(repo, state)
	assert_gt(half.size(), 0, "some arm has a piece")
	var report := []
	for arm: String in half:
		var radius := float(ArmyGround.arm_radius(repo, arm))
		report.append("%s %.0f m, a figure %.0f m (radius %.0f)" % [arm, half[arm][0], half[arm][1], radius])
		assert_lte(float(half[arm][0]), radius + float(half[arm][1]), "%s: past its radius by a figure at most" % arm)
	gut.p("half extents (pack metres): %s; army_slot_spacing_m %.0f" % [", ".join(report), repo.bal("army_slot_spacing_m")])
	var largest := 0
	for arm: String in repo.army_clearance:
		largest = maxi(largest, ArmyGround.arm_radius(repo, arm))
	assert_gte(int(repo.bal("army_slot_spacing_m")), 2 * largest,
		"the camp lattice's pitch holds two of the widest units (%s)" % ", ".join(report))
