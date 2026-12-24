extends SessionTest
## The house type table and its tuning keys. The meshes
## themselves are asserted by test_map3d_houses_meshes.gd.

const ROLES := ["landmark", "house", "barn"]
## Roles the bake lays by their own rules, never drawn for a plot: a town's
## walls (bake_houses.fortify), a port's pier (bake_houses.harbour)
## and the ships moored at it.
const LAID_ROLES := ["wall", "pier", "ship"]
const GROUPS := ["capital", "city", "fort", "town", "village"]
## The runtime reads these of the bake's table too.
const BAKE_KEYS := ["house_max_drop_m", "ground_max_drop_m", "house_max_slope", "house_shore_min_m", "house_port_shore_min_m",
	"house_height_min", "house_height_max"]
## How a type stands (Map3DHouses.seat_of): on its highest ground (also where the row names none), on
## the sea as a pier or a ship, following the ground as a small thing, or not seated at all as a wall.
const SEATS := ["", "highest", "sea", "water", "own", "ground", "wall"]


func before_all() -> void:
	session.run(&"start_campaign", [42])


func test_the_table_loads_and_every_row_is_well_formed() -> void:
	var rows: Dictionary = session.kernel.data.map3d_houses
	assert_gt(rows.size(), 6, "the type table has a usable set of houses")
	for type: String in rows:
		var r: Dictionary = rows[type]
		assert_true(ROLES.has(String(r["role"])) or LAID_ROLES.has(String(r["role"])),
			type + " has a known role")
		assert_gte(float(r["weight"]), 0.0, type + " has a weight; at 0 the bake never picks it by itself")
		assert_gt(float(r["footprint_m"]), 0.0, type + " has a footprint")
		assert_gt(float(r["height_m"]), 0.0, type + " has a height")
		assert_true(GROUPS.has(String(r["min_group"])), type + " names a settlement group")
		assert_true(SEATS.has(String(r.get("seat", ""))), type + " names a seat Map3DHouses.seat_of knows")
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


func _group_allows(group: String, min_group: String) -> bool:
	var order := GROUPS.duplicate()
	order.reverse()   # village .. capital, smallest first
	return order.find(group) >= order.find(min_group)


## The bake turns the windmills' sails (tools/map3d/bake_works.py) into the wind the map draws.
func test_the_windmills_are_baked_for_the_maps_wind() -> void:
	var wind := Map3DLayerWind.new()
	assert_eq(float(session.kernel.data.map3d_bake["windmill_wind_deg"]), wind.deg)
	wind.free()
