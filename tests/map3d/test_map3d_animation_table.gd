extends GutTest
## map3d_animation.csv against the resolvers (Map3DSituations) and the models:
## every situation a resolver emits has a row, every row's situation is
## one a resolver emits, and every row's action names a clip some figure the map
## draws carries, or a clip kind an arm's art lists (army_art.csv's duel column: HIT, DEATH).

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


func test_every_required_situation_has_an_all_row() -> void:
	for situation: String in Map3DSituations.REQUIRED:
		assert_ne(Map3DAnimator.row_of(repo.map3d_animation, situation).action, "", situation + " has an `all` row")


func test_every_row_is_a_situation_a_resolver_emits() -> void:
	var stances: Array = repo.battle_stances.keys()
	for situation: String in repo.map3d_animation:
		assert_true(Map3DSituations.known(situation, stances), situation + " is emitted by a resolver")
		for row: FigureClip in repo.map3d_animation[situation]:
			assert_true(row.arm == "all" or repo.army_art.has(row.arm), "%s's arm %s is an army model" % [situation, row.arm])
			assert_gt(row.blend_s, -0.0001, situation + " blends over no negative time")


## The figures the map draws: its units, its characters (the king), its signals.
const MODEL_DIRS := ["res://scenes/models/units", "res://scenes/models/characters", "res://scenes/models/signals"]


func test_every_action_is_a_clip_a_model_carries_or_a_kind_its_art_lists() -> void:
	var players: Array = []  # one AnimationPlayer of each drawn figure, freed at the end
	for dir: String in MODEL_DIRS:
		for f: String in DirAccess.get_files_at(dir):
			if not f.ends_with(".tscn"):
				continue
			var node: Node = (load(dir + "/" + f) as PackedScene).instantiate()
			for player: AnimationPlayer in node.find_children("*", "AnimationPlayer", true, false):
				player.get_parent().remove_child(player)
				players.append(player)
			node.free()
	assert_gt(players.size(), 5, "the unit, king and signal figures are found")
	var kinds: Dictionary = {}  # every clip kind an arm's art lists (army_art.csv duel column)
	for model: String in repo.army_art:
		for kind: String in repo.army_art[model].duel:
			kinds[kind] = true
	for situation: String in repo.map3d_animation:
		for row: FigureClip in repo.map3d_animation[situation]:
			var action := row.action
			var found := kinds.has(action) or players.any(func(p: AnimationPlayer) -> bool: return Map3DAnimator.clip_named(p, action) != "")
			assert_true(found, "%s's %s is a clip or a clip kind of some figure" % [situation, action])
	for player: AnimationPlayer in players:
		player.free()


func test_the_regiment_picks_in_the_old_order() -> void:
	var pick := func(walking: bool, order: String, stance: String, battle: String) -> String:
		return Map3DAnimator.pick(repo.map3d_animation, Map3DSituations.regiment(walking, order, stance, battle)).action
	assert_eq(pick.call(true, ArmySystem.ORDER_MARCH, "", "DEFEND"), "MARCH", "walking wins over a battle's pose")
	for action: String in ["ATTACK", "DEFEND", "GARRISON", "MARCH"]:
		assert_eq(pick.call(false, ArmySystem.ORDER_STANDBY, "hold", action), action, "the battle's " + action + " wins over a stance")
	assert_eq(pick.call(false, ArmySystem.ORDER_GARRISON, "", "SECRET"), "GARRISON", "a battle action with no row plays the order's clip")
	assert_eq(pick.call(false, ArmySystem.ORDER_STANDBY, "hold", ""), "DEFEND", "the Hold stance stands in DEFEND")
	assert_eq(pick.call(false, ArmySystem.ORDER_STANDBY, "steady", ""), "STANDBY", "a stance with no row plays its order's clip")


func test_a_row_for_the_arm_wins_over_all() -> void:
	var rows: Dictionary[String, Array] = {"x": [
		SuiteData.filled(FigureClip.new(), {"situation": "x", "arm": "all", "action": "A", "priority": 1, "blend_s": 0.1}),
		SuiteData.filled(FigureClip.new(), {"situation": "x", "arm": "cavalry", "action": "B", "priority": 1, "blend_s": 0.2})]}
	assert_eq(Map3DAnimator.row_of(rows, "x", "cavalry").action, "B")
	assert_eq(Map3DAnimator.row_of(rows, "x", "infantry").action, "A")
	assert_eq(Map3DAnimator.row_of(rows, "x").action, "A")
	assert_eq(Map3DAnimator.pick(rows, ["nothing"]).action, "", "no situation with a row: nothing")
