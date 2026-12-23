extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
const SuiteData := preload("res://tests/suite_data.gd")
## The dust a marching column raises (Map3DLayerDust, Map3DDustGround): puffs by the metres walked,
## at the figures' feet and behind the rear rank, one shape at every pace, held by a paused clock,
## settled after a halt, and as much as the ground, the weather and the arm give.

const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0],
	"pack_px": [2560, 929], "sea_y": 5.0}


## A units layer whose drawn spots and pieces the test sets.
@warning_ignore("missing_tool")
class FakeUnits extends Map3DLayerUnits:
	var pos: Dictionary = {}
	var pieces: Dictionary = {}

	func shown_positions() -> Dictionary: return pos
	func built_piece(code: String) -> Map3DPiece: return pieces.get(code)


## A weather whose look the test sets: (wet, mud, snow, overcast).
class FakeWeather extends Map3DLayerWeather:
	var now := Color(0, 0, 0, 0)

	func look_at(_xz: Vector2) -> Color: return now


var _s: GameState
var _clock := 1
var _share := 0.0
var _ctx: Map3DContext
var _dust: Map3DLayerDust
var _units: FakeUnits
var _weather: FakeWeather
var _h := 0.0


func before_each() -> void:
	var repo := SuiteData.repo()
	_s = SuiteData.campaign(repo, 42)
	_clock = 1
	_share = 0.0
	_ctx = Map3DContext.new(repo, WORLD)
	_ctx.cam.view_size = Vector2(800, 450)
	_ctx.game.state_fn = func() -> GameState: return _s
	_ctx.game.clock_fn = func() -> int: return _clock
	_ctx.game.day_fn = func() -> float: return _share
	_ctx.height_fn = func(_xz: Vector2) -> float: return 50.0
	repo.routes = {}  # open country: no road, no water
	repo.rivers = {}
	var host := Node3D.new()
	add_child_autofree(host)
	_units = FakeUnits.new()
	_units.name = "Units"
	_units.shown = true
	host.add_child(_units)
	_dust = Map3DLayerDust.new()
	host.add_child(_dust)
	_weather = FakeWeather.new()
	_dust.bind(_ctx, _ctx.cam, _ctx.game, _weather)
	var ref_m := Map3DGeometry.distance_for_bar(repo, WORLD, repo.bal("map3d_zoom_start_scale"), 450.0)
	_h = Map3DUnits.height_m(repo, repo.bal("map3d_fov_deg"), 450.0, ref_m) * repo.bal("map3d_piece_size")


## A piece of `n` figures abreast across its way (it walks east), standing about `at`.
func _piece(code: String, n: int, footprint: String, at := Vector2.ZERO) -> void:
	var node := Node3D.new()
	_units.add_child(node)
	var figs := []
	for i in n:
		var fig := Node3D.new()
		node.add_child(fig)
		fig.position = Vector3(0, 0, (float(i) - float(n - 1) * 0.5) * _h * 0.5)
		figs.append(fig)
	node.position = Vector3(at.x, 50.0, at.y)
	var piece := Fixture.piece(node, [], figs)
	piece.build.footprint = footprint
	_units.pieces[code] = piece


## `code` walks `heights` east in strides of `stride` piece heights, the day going on by `days`.
func _march(code: String, heights: float, stride := 0.1, days := 0.0) -> void:
	var n := int(round(heights / stride))
	for i in n:
		var to: Vector2 = _units.pos.get(code, Vector2.ZERO) + Vector2(_h * stride, 0)
		_units.pos[code] = to
		if _units.pieces.has(code):
			_units.pieces[code].build.node.position = Vector3(to.x, 50.0, to.y)
		_share += days / float(n)
		_dust.step()


func _start(code: String) -> void:
	_units.pos[code] = Vector2.ZERO
	_dust.step()


func _puffs(code: String, kind: String) -> Array:
	var out := []
	for row: Dictionary in _dust.rows_of(code):
		var b: PackedFloat32Array = row[kind]
		for i in range(0, b.size(), Map3DLayerDust.STRIDE):
			out.append({"at": Vector3(b[i + 3], b[i + 7], b[i + 11]), "share": b[i + 14]})
	return out


func test_dust_rises_only_while_a_piece_walks_and_the_clock_runs() -> void:
	_start("r")
	_clock = 0
	_march("r", 1.0)
	assert_eq(_dust.puff_count(), 0, "a paused clock raises nothing")
	_clock = 1
	_march("r", 3.0)
	var n := _dust.puff_count()
	assert_gt(n, 10, "a walking column raises dust")
	_dust.step()
	assert_eq(_dust.puff_count(), n, "a column that stands raises no more")


func test_the_cloud_keeps_one_length_at_every_pace() -> void:
	_piece("fast", 1, "cavalry")
	_piece("slow", 1, "cavalry")
	_start("fast")
	_start("slow")
	_march("fast", 10.0, 0.4, 0.2)
	var fast := _dust.puff_count("fast")
	_dust.clear()
	_start("slow")
	_march("slow", 10.0, 0.02, 0.9)  # a fifth of the pace: more than settle_days to walk its tail
	assert_almost_eq(float(_dust.puff_count("slow")), float(fast), 2.0, "slow guns and fast horse trail one shape")
	var rows := _dust.rows_of("slow")
	assert_almost_eq(float(rows[-1]["run"]) - float(rows[0]["run"]), _dust.tail_share * _h, _h * 0.35, "a tail long")


func test_a_pause_holds_the_dust_and_a_halt_settles_it() -> void:
	_start("r")
	_march("r", 6.0)
	var n := _dust.puff_count()
	var run := _dust.run_of("r")
	_clock = 0
	for i in 5:
		_dust.step()
	assert_eq(_dust.run_of("r"), run, "a paused clock holds every puff where it is")
	_clock = 1
	_dust.step()
	assert_almost_eq(_dust.run_of("r"), run, 0.01, "and the clock's start jumps nothing")
	_share += _dust.settle_days * 0.5
	_dust.step()
	assert_between(_dust.puff_count(), 1, n - 1, "a halted column's dust thins")
	_share += _dust.settle_days * 0.55
	_dust.step()
	assert_eq(_dust.puff_count(), 0, "and has settled in half a day")
	_march("r", 0.5)
	assert_lt(_dust.rows_of("r").size(), 5, "it raises none for the time it stood")


func test_a_jump_raises_no_dust_across_the_gap() -> void:
	_start("r")
	_units.pos["r"] = Vector2(_h * 40.0, 0)
	_dust.step()
	assert_eq(_dust.puff_count(), 0, "a snapped piece leaves no trail of dust behind it")


func test_the_dust_of_a_unit_drawn_no_more_settles_and_a_load_clears_the_air() -> void:
	_start("r")
	_march("r", 5.0)
	_units.pos.erase("r")
	_share += 0.1
	_dust.step()
	assert_gt(_dust.puff_count(), 0, "its dust hangs on where it rose")
	_share += _dust.settle_days
	_dust.step()
	assert_eq(_dust.puff_count(), 0)
	assert_eq(_dust.run_of("r"), 0.0, "and the column is forgotten")
	_start("r")
	_march("r", 5.0)
	_s.day += 9
	_dust.step()
	assert_eq(_dust.puff_count(), 0, "another day: another game's dust is gone")
	_march("r", 5.0)
	_units.shown = false
	_dust.step()
	assert_eq(_dust.puff_count(), 0, "symbols raise none")


func test_puffs_rise_at_the_figures_feet_and_the_cloud_behind_them() -> void:
	_piece("r", 3, "cavalry")
	_start("r")
	_march("r", 3.0)
	var row: Dictionary = _dust.rows_of("r")[-1]
	assert_eq((row["feet"] as PackedFloat32Array).size() / Map3DLayerDust.STRIDE, 3, "one at each figure's feet")
	var here: Vector3 = row["at"]
	for p: Dictionary in _puffs("r", "feet").slice(-3):
		assert_lt(absf(float(p["at"].x) - here.x), _h * _dust.feet_spread * 1.01)
		assert_eq(float(p["at"].y), 50.0, "on the ground he stands on")
	for p: Dictionary in _puffs("r", "cloud").slice(-1):
		assert_almost_eq(float(p["at"].x), here.x - _dust.cloud_back * _h, _h * 0.01, "the cloud behind the rear rank")


func test_low_draws_the_cloud_without_the_feet() -> void:
	_dust.qual = Map3DQualityView.new(_ctx.repo, Map3DQuality.row(_ctx.repo, "low"))
	_piece("r", 3, "cavalry")
	_start("r")
	_march("r", 3.0)
	assert_eq(_puffs("r", "feet").size(), 0)
	assert_gt(_puffs("r", "cloud").size(), 3)


func test_a_puff_is_written_once() -> void:
	_piece("r", 3, "cavalry")
	_start("r")
	_march("r", 2.0)
	var rows := _dust.rows_of("r").size()
	var writes := _dust.writes()
	assert_lte(writes, rows, "the buffer is written only when a row rises")
	for i in 20:
		_share += 0.001
		_dust.step()
	assert_eq(_dust.writes(), writes, "the dust that hangs costs no write")


func test_a_battle_raises_no_march_dust() -> void:
	_piece("r", 3, "infantry")
	_units.pieces["r"] = Fixture.battle(_units.pieces["r"].build.node)
	_start("r")
	_march("r", 3.0)
	assert_eq(_dust.puff_count(), 0)


func test_horse_raise_more_than_foot() -> void:
	_piece("horse", 1, "cavalry")
	_piece("foot", 1, "infantry")
	for code: String in ["horse", "foot"]:
		_start(code)
		_march(code, 1.0)
	assert_gt(float(_puffs("horse", "cloud")[0]["share"]), float(_puffs("foot", "cloud")[0]["share"]))


func test_the_ground_and_the_weather_say_how_much_rises() -> void:
	var g := _dust.ground
	var here := Vector2(1000, 1000)
	var dry := g.at(here)
	assert_almost_eq(dry.x, Map3DDustGround.PLAIN, 0.001, "open grass, half")
	_weather.now = Color(1, 0, 0, 0.7)
	assert_lt(g.at(here).x, 0.05, "next to none in the rain")
	_weather.now = Color(0.6, 1, 0, 0.3)
	assert_lt(g.at(here).x, 0.05, "nor in the mud")
	_weather.now = Color(0, 0, 1, 0.6)
	assert_almost_eq(g.at(here).x, g.snow, 0.001, "snow flies as powder")
	assert_eq(g.at(here).y, 1.0, "and is white")
	assert_eq(dry.y, 0.0, "earth is not")
	_ctx.height_fn = func(_xz: Vector2) -> float: return 5.0
	assert_eq(g.at(here).x, 0.0, "nothing on the sea")


func test_a_road_gives_whole_dust_and_a_river_none() -> void:
	var px := _ctx.to_pack(Vector2(1000, 1000))
	_ctx.repo.routes = {"a": {"group": "trails", "polyline": PackedVector2Array([px, px + Vector2(40, 0)])},
		"s": {"group": "searoutes", "polyline": PackedVector2Array([px + Vector2(0, 20), px + Vector2(40, 20)])}}
	_ctx.repo.rivers = {"w": {"polyline": PackedVector2Array([px + Vector2(0, 40), px + Vector2(40, 40)])}}
	_dust.ground.bind(_ctx, _weather)
	assert_eq(_dust.ground.at(_ctx.to_world(px + Vector2(20.5, 0.5))).x, 1.0, "a trail")
	assert_almost_eq(_dust.ground.at(_ctx.to_world(px + Vector2(20.5, 20.5))).x, Map3DDustGround.PLAIN, 0.001, "a ship's way is no road")
	assert_eq(_dust.ground.at(_ctx.to_world(px + Vector2(20.5, 40.5))).x, 0.0, "a ford")


func test_the_ground_names_what_the_foot_sounds_on() -> void:
	var px := _ctx.to_pack(Vector2(1000, 1000))
	var at := func(dx: float, dy: float) -> String: return _dust.ground.tread_at(_ctx.to_world(px + Vector2(dx, dy)))
	_ctx.repo.routes = {"a": {"group": "trails", "polyline": PackedVector2Array([px, px + Vector2(40, 0)])},
		"b": {"group": "roads", "polyline": PackedVector2Array([px + Vector2(10, 0), px + Vector2(10, 40)])}}
	_ctx.repo.rivers = {"w": {"polyline": PackedVector2Array([px + Vector2(0, 30), px + Vector2(40, 30)])}}
	_dust.ground.bind(_ctx, _weather)
	assert_eq(at.call(20.5, 0.5), "ROAD")
	assert_eq(at.call(20.5, 10.5), "GRASS", "open ground")
	assert_eq(at.call(10.5, 30.5), "ROCK", "a stone bridge")
	assert_eq(at.call(30.5, 30.5), "MUD", "a ford")
	_weather.now = Color(1, 0, 0, 0.7)
	assert_eq(at.call(20.5, 0.5), "MUD", "a road in the rain")
	_weather.now = Color(0, 0, 1, 0.6)
	assert_eq(at.call(20.5, 10.5), "SNOW")


## Every ground texture's row says what it gives a march (map3d_ground_kinds.csv; that the rows
## are the build's textures in its order is test_map3d_ground_grain's).
func test_every_ground_texture_has_its_share_and_tread() -> void:
	var kinds := SuiteData.repo().map3d_ground_kinds
	var by_name := {}
	for id: int in kinds:
		var row: Dictionary = kinds[id]
		var share := float(row["dust"])
		assert_true(share >= 0.0 and share <= 1.0, "%s: a share" % row["texture"])
		assert_has(Map3DDustGround.TREADS, String(row["tread"]), String(row["texture"]))
		by_name[String(row["texture"])] = row
	assert_eq(by_name["p2_snow"]["tread"], Map3DDustGround.SNOW)
	assert_gt(float(by_name["dirt_floor"]["dust"]), float(by_name["g2_crop_a"]["dust"]))
	assert_gt(float(by_name["g2_crop_a"]["dust"]), float(by_name["g2_meadow_a"]["dust"]))


## A see-through pass of a figure drawn after the dust stands bright in it while his body fades.
func test_the_dust_is_drawn_over_every_pass_a_figure_wears() -> void:
	assert_eq(_dust.material().render_priority, Map3DPriority.DUST)
	var seen := 0
	for f: String in DirAccess.get_files_at("res://scenes/map3d/materials"):
		if f.begins_with("unit_") and f.ends_with(".tres"):
			seen += 1
			assert_lt((load("res://scenes/map3d/materials/" + f) as Material).render_priority, Map3DPriority.DUST, f)
	assert_gt(seen, 7)


func test_by_day_the_puffs_wear_their_own_colours_and_a_low_sun_warms_them() -> void:
	var sun := Map3DSun.new()
	sun.name = "Sun"
	sun.day_color = Color(1.0, 0.96, 0.89)
	_dust.get_parent().add_child(sun)
	_dust.bind(_ctx, _ctx.cam, _ctx.game, _weather)
	_piece("a", 1, "cavalry")
	sun.light_color = sun.day_color
	sun.light_energy = sun.day_energy
	_start("a")
	assert_almost_eq(_dust.material().get_shader_parameter("sun_color") as Vector3, Vector3.ONE, Vector3.ONE * 0.001)
	sun.light_color = sun.low_color
	_dust.step()
	var low: Vector3 = _dust.material().get_shader_parameter("sun_color")
	assert_lt(low.z, low.x, "a low sun is warmer")
