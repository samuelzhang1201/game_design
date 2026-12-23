extends SessionTest
## A battle's windows through a real GameRoot: the stand-off on, the king beside the crown's line, the
## clock run until his decision opens. The tests of each window extend this.

const SuiteData := preload("res://tests/suite_data.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const Play := preload("res://tests/invasion_play.gd")
const RunDir := preload("res://tests/run_dir.gd")

## A world the size of the pack, empty: the map view loads it headless.
const WORLD := {"m_per_px": 50.0, "pack_origin": [-64000.0, -23220.0], "pack_px": [2560, 929], "sea_y": 5.0}
var _fixture := RunDir.dir("battle_parley_panel").path_join("world.tscn")
var old_data: DataRepository
var _locale := ""


func before_all() -> void:
	var root := Node3D.new()
	root.name = "Fixture"
	root.set_meta("map3d_world", WORLD)
	var packed := PackedScene.new()
	packed.pack(root)
	ResourceSaver.save(packed, _fixture)
	root.free()
	Map3DView.world_override = _fixture


func after_all() -> void:
	Map3DView.world_override = ""
	Map3DWorldCache.clear()


## The stand-off on, the king beside the crown's line (his reach takes in the
## line it deploys to), so the parley stops for the player.
func before_each() -> void:
	_locale = TranslationServer.get_locale()
	old_data = session.kernel.data
	var repo := SuiteData.with_standoff(SuiteData.open_country(SuiteData.repo()))
	repo.balance["king_battle_reach_m"] = 10000
	repo.balance["map3d_default"] = 1.0
	repo.balance["time_day_seconds"] = 8.0
	session.use_data(repo)
	session.run(&"restart")
	session.run(&"adopt_state", [Scenario.contact(repo, 10)])
	session.run(&"adopt_state", [session.kernel.state])
	var at := Units.at_m(repo, session.kernel.state, String(Play.land_regiments(repo, 400)[0]))
	session.fixture(func(s: GameState) -> void:
		s.king_state["x_m"] = at.x
		s.king_state["y_m"] = at.y)


func after_each() -> void:
	TranslationServer.set_locale(_locale)
	session.run(&"restart")
	session.use_data(old_data)


## A GameRoot on the court whose clock runs at `speed` until the parley opens: every
## face-off notice is answered with its Continue button, as the player would.
func _to_parley(speed: int) -> GameRoot:
	var root: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	add_child_autofree(root)
	await wait_process_frames(2)
	root.set_process(false)
	root.force_map3d_scene(true)
	root._switch_to(GameShell.State.COURT)
	await wait_process_frames(2)
	session.clock.set_speed(speed)
	var parley := _parley(root)
	var encounter: BattleEncounterPanel = root.get_node("BattleEncounterPanel")
	for i: int in 12:
		if parley == null:
			break
		if parley.visible:
			break
		if encounter.visible:
			(encounter.find_child("Continue", true, false) as Button).pressed.emit()
		root._process(8.0)
	return root


## The shell's parley window; null (and a failed assert) when it has none.
func _parley(root: GameRoot) -> BattleParleyPanel:
	var parley := root.get_node_or_null("BattleParleyPanel") as BattleParleyPanel
	assert_not_null(parley, "the shell makes the parley's window")
	return parley


func _pending() -> Dictionary:
	return BattlePresentation.decision(session.kernel.data, session.kernel.state, session.kernel.query(&"pending_decision"))
