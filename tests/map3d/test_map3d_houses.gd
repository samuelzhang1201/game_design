extends SessionTest
## Map3DHouses: which baked houses are shown, and where
## Pure — no world, no terrain, no session beyond
## the data repository.

const RunDir := preload("res://tests/run_dir.gd")
var _csv := RunDir.dir("map3d_houses").path_join("test_map3d_houses.csv")

var _houses: Dictionary = {}


func before_all() -> void:
	session.run(&"start_campaign", [42])
	var f := FileAccess.open(_csv, FileAccess.WRITE)
	f.store_line("burg_code,rank,x_m,z_m,yaw_deg,type,scale,height_scale")
	f.store_line("alpha,0,100,200,10,chapel,1.0,1.5")
	f.store_line("alpha,1,120,200,90,cottage_a,0.95,1.1")
	f.store_line("alpha,2,140,220,180,barn,0.9,0.8")
	f.store_line("beta,0,5000,200,0,chapel,1.0,1.4")
	f.store_line("beta,1,5020,200,45,cottage_a,1.0,0.9")
	f.close()
	_houses = Map3DHouses.load_csv(_csv)


func test_the_csv_loads_grouped_by_burg_and_sorted_by_rank() -> void:
	assert_eq(_houses.size(), 2)
	var alpha: Array = _houses["alpha"]
	assert_eq(alpha.size(), 3)
	assert_eq(int(alpha[0]["rank"]), 0)
	assert_eq(alpha[0]["at"], Vector2(100, 200))
	assert_eq(String(alpha[2]["type"]), "barn")
	assert_almost_eq(float(alpha[0]["height_scale"]), 1.5, 0.001)


func test_a_missing_file_is_empty_not_an_error() -> void:
	assert_eq(Map3DHouses.load_csv("user://no_such_houses.csv"), {})


func test_a_settlement_out_of_range_is_not_built_at_all() -> void:
	var pos := {"alpha": Vector2(100, 200), "beta": Vector2(5000, 200)}
	assert_eq(Map3DHouses.visible_burgs(_houses, pos, Vector2(100, 200), 1000.0, 9999), ["alpha"])
	assert_eq(Map3DHouses.visible_burgs(_houses, pos, Vector2(100, 200), 100000.0, 9999), ["alpha", "beta"], "nearest first")


func test_the_budget_drops_the_farthest_settlements_whole() -> void:
	var pos := {"alpha": Vector2(100, 200), "beta": Vector2(5000, 200)}
	assert_eq(Map3DHouses.visible_burgs(_houses, pos, Vector2(100, 200), 100000.0, 3), ["alpha"])


## The bake's width stretch and tint
## indices load, and a blank cell means "no stretch, hash the tint".
func test_the_bakes_stretch_and_tint_columns_load() -> void:
	var path := RunDir.dir("map3d_houses").path_join("variants.csv")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_line("burg_code,rank,x_m,z_m,yaw_deg,type,scale,height_scale,stretch,wall,roof")
	f.store_line("a,0,0,0,0,cottage_a,1.0,1.0,1.2,9,14")
	f.store_line("a,1,50,0,0,cottage_a,1.0,1.0,,,")
	f.close()
	var rows: Array = Map3DHouses.load_csv(path)["a"]
	assert_almost_eq(float(rows[0]["stretch"]), 1.2, 0.0001)
	assert_eq(int(rows[0]["wall"]), 9)
	assert_eq(int(rows[0]["roof"]), 14)
	assert_eq(float(rows[1]["stretch"]), 1.0)
	assert_eq(int(rows[1]["wall"]), -1)


## A crane stands on its quay's walk and a watermill at its river's water: their rows say how high.
func test_a_building_with_a_height_of_its_own_does_not_take_the_grounds() -> void:
	var path := RunDir.dir("map3d_houses").path_join("own_height.csv")
	var f := FileAccess.open(path, FileAccess.WRITE)
	f.store_line("burg_code,rank,x_m,z_m,yaw_deg,type,scale,height_scale,stretch,wall,roof,y_m")
	f.store_line("a,0,0,0,0,harbour_crane,1.0,1.0,1.0,,,9.1")
	f.store_line("a,1,50,0,0,cottage_a,1.0,1.0,1.0,3,4,")
	f.close()
	var rows: Array = Map3DHouses.load_csv(path)["a"]
	var ground := func(_xz: Vector2) -> float: return 30.0
	var box := AABB(Vector3(-4, 0, -8), Vector3(8, 20, 16))
	var seat := func(row: Dictionary) -> float:
		return Map3DHouses.seat_of(row, session.kernel.data.map3d_houses[row["type"]], box, 5.0, 2.0, 1.0, 3, 0.0, ground).y
	assert_almost_eq(seat.call(rows[0]), 9.1, 0.001)
	assert_almost_eq(seat.call(rows[1]), 30.0, 0.001)


func test_a_baked_tint_wins_over_the_position_hash() -> void:
	var h := {"at": Vector2(123.4, 567.8), "wall": 9, "roof": 14}
	assert_eq(Map3DHouses.variant_of(h, 16, 0), 9)
	assert_eq(Map3DHouses.variant_of(h, 16, 1), 14 % 16)
	assert_eq(Map3DHouses.variant_of(h, 8, 0), 1, "wrapped into a smaller table")
	assert_eq(Map3DHouses.variant_of({"at": h["at"], "wall": -1}, 16, 0), Map3DHouses.variant_of({"at": h["at"]}, 16, 0))


## The stretch widens the house along ITS OWN x (turned with the yaw), by
## hand: yaw 90 degrees puts local x on world -z... the basis x column is
## scale * stretch long, the z column scale long, the y scale * height_scale.
func test_the_stretch_widens_the_house_along_its_own_x() -> void:
	var h := {"at": Vector2.ZERO, "yaw_deg": 90.0, "scale": 2.0, "height_scale": 1.5, "stretch": 1.2}
	var t := Map3DHouses.transform_of(h, 0.0)
	assert_almost_eq(t.basis.x.length(), 2.4, 0.0001)
	assert_almost_eq(t.basis.y.length(), 3.0, 0.0001)
	assert_almost_eq(t.basis.z.length(), 2.0, 0.0001)
	assert_almost_eq(absf(t.basis.x.z), 2.4, 0.0001, "yawed a quarter turn: local x along world z")
	assert_gt(t.basis.determinant(), 0.0, "never mirrored")
	var plain := Map3DHouses.transform_of({"at": Vector2.ZERO, "yaw_deg": 90.0, "scale": 2.0, "height_scale": 1.5}, 0.0)
	assert_almost_eq(plain.basis.x.length(), 2.0, 0.0001)
