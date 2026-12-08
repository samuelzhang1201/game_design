extends SessionTest
## The house type table and its tuning keys (spec 2026-09-20 §5). The meshes
## themselves are asserted by test_map3d_houses_meshes.gd once Task 3 has
## generated them.

const ROLES := ["landmark", "house", "barn"]
## Roles the bake lays by their own rules, never drawn for a plot: a town's
## walls (bake_houses.fortify), a port's pier (bake_houses.harbour) —
## owner 2026-10-01 — and the ships moored at it (2026-10-04).
const LAID_ROLES := ["wall", "pier", "ship"]
const GROUPS := ["capital", "city", "fort", "town", "village"]
## Redesign owner 2026-09-20 (lanes, not a jittered grid): the density/edge/
## spacing/road-align/per-population keys are gone, replaced by the
## house_count_<group> targets and the lane_*/plot_step_m keys that grow the
## lanes themselves.
const BAKE_KEYS := ["house_built_share", "house_m2_each_capital", "house_m2_each_city",
	"house_m2_each_town", "house_m2_each_fort", "house_m2_each_village",
	"house_barn_ratio", "house_foot_min",
	"house_max_slope", "house_shore_min_m", "house_port_shore_min_m",
	"house_landmark_search_m", "house_yaw_jitter_deg", "house_gap_m",
	"house_height_min", "house_height_max", "house_count_capital", "house_count_city",
	"house_count_town", "house_count_fort", "house_count_village",
	"lane_seeds", "lane_step_m", "lane_wander_deg", "lane_branch_chance",
	"lane_max_depth", "lane_half_width_m", "plot_step_m"]


func before_all() -> void:
	session.run(&"start_campaign", [42])


func test_the_table_loads_and_every_row_is_well_formed() -> void:
	var rows: Dictionary = session.kernel.data.map3d_houses
	assert_gt(rows.size(), 6, "the type table has a usable set of houses")
	for type: String in rows:
		var r: Dictionary = rows[type]
		assert_true(ROLES.has(String(r["role"])) or LAID_ROLES.has(String(r["role"])),
			type + " has a known role")
		assert_gt(float(r["weight"]), 0.0, type + " has a positive weight")
		assert_gt(float(r["footprint_m"]), 0.0, type + " has a footprint")
		assert_gt(float(r["height_m"]), 0.0, type + " has a height")
		assert_true(GROUPS.has(String(r["min_group"])), type + " names a settlement group")
		assert_true(session.kernel.data.terrain_palette.has(String(r["roof"])),
			type + "'s roof colour is in terrain_palette.csv")


func test_every_settlement_group_can_be_filled() -> void:
	# a village must find a landmark, a house and a barn, or it draws nothing
	for group: String in GROUPS:
		for role: String in ROLES:
			var found := false
			for type: String in session.kernel.data.map3d_houses:
				var r: Dictionary = session.kernel.data.map3d_houses[type]
				if String(r["role"]) == role and _group_allows(group, String(r["min_group"])):
					found = true
			assert_true(found, group + " can be given a " + role)


## The bake's own keys (tools/map3d/bake_houses.py reads them; no GDScript
## would notice one gone) and every tier's house budget. balance.csv's keys
## are DataRepository.bal's to assert.
func test_the_tuning_keys_exist() -> void:
	for k: String in BAKE_KEYS:
		assert_true(session.kernel.data.map3d_bake.has(k), "map3d_bake.csv has " + k)
	for tier: String in session.kernel.data.graphics_quality:  # Map3DQuality.num reads a missing one as 0 houses
		assert_true(session.kernel.data.graphics_quality[tier].has("house_budget"), tier + " has a house_budget")


func test_the_buffer_ring_is_not_empty() -> void:
	# the whole point of §4, now read off the derivation itself (density v4):
	# the cluster is house_built_share of the built ground it stands on, so
	# the ring from the last house out to the footprint's edge is built
	# ground with no houses on it
	var share: float = session.kernel.data.map3d_bake["house_built_share"]
	assert_lt(share, 1.0, "houses stop inside the footprint")
	assert_gt(share, 0.0, "the cluster is built ground at all")


func _group_allows(group: String, min_group: String) -> bool:
	var order := GROUPS.duplicate()
	order.reverse()   # village .. capital, smallest first
	return order.find(group) >= order.find(min_group)
