extends RefCounted
## A field battle drawn up on the 3D map, for the suites of the shows that play before one
## (Map3DDuelShow, Map3DEnvoyShow, Map3DRiteShow).

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")
const Scenario := preload("res://tests/fixtures/battle_scenario.gd")
const FLAGS := "res://assets/2D/flags/realms/national_flags.tres"


static func __ctx(test: GutTest, repo: DataRepository, state: GameState) -> Map3DContext:
	var ctx := Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 50.0})
	ctx.game.state_fn = func() -> GameState: return state
	ctx.cam.view_size = Vector2(2560, 1600)
	ctx.cam.camera = Camera3D.new()
	test.add_child_autofree(ctx.cam.camera)
	ctx.cam.camera.position = Vector3(0, 500, 500)
	ctx.cam.camera.look_at(Vector3.ZERO)
	return ctx


static func __layer(test: GutTest, ctx: Map3DContext) -> Map3DLayerUnits:
	var layer := Map3DLayerUnits.new()
	layer.realm_flags = load(FLAGS)
	test.add_child_autofree(layer)
	layer.bind(ctx, ctx.cam, ctx.game)
	layer.shown = true
	layer.refresh()
	return layer


## The fixture's field battle the day after its contact, both units in their cells on the stand-off's
## lines, `gap_m` of open ground between them, the camera on it: {repo, state, ctx, layer, own, foe}.
static func stand(test: GutTest, gap_m := 3000) -> Dictionary:
	var repo := SuiteData.with_standoff(SuiteData.open_country(Play.open_on_invasion(SuiteData.repo())))
	repo.balance["battle_standoff_gap_m"] = gap_m
	repo.balance["battle_deploy_step_m"] = gap_m + 1000  # both reach their lines within the day
	var state := Scenario.contact(repo, 10)
	var foe := String(state.foes.keys()[0])
	var own := ""
	for code: String in state.regiments:
		if Vector2(state.regiments[code].x_m, state.regiments[code].y_m).distance_to(
				Vector2(state.foes[foe].x_m, state.foes[foe].y_m)) < 2000:
			own = code
	test.assert_false(BattleContacts.discover_contacts(repo, state).is_empty())
	state.day += 1
	BattleDeployment.deploy_day(repo, state, state.battles[0])
	test.assert_eq((state.battles[0].ground.formed_day as Dictionary).size(), 2, "both are drawn up")
	var ctx := __ctx(test, repo, state)
	var at := ctx.to_world(Units.position_of(repo, state, Units.row(repo, own, state)))
	ctx.cam.camera.position = Vector3(at.x, 500.0, at.y + 500.0)
	ctx.cam.camera.look_at(Vector3(at.x, 0.0, at.y))
	return {"repo": repo, "state": state, "ctx": ctx, "layer": __layer(test, ctx), "own": own, "foe": foe}
