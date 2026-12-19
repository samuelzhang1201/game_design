extends GutTest
## map3d_animation.csv against the resolvers (Map3DSituations) and the models
## (#739): every situation a resolver emits has a row, every row's situation is
## one a resolver emits, and every row's action names a clip the arm's models
## carry, or a clip kind its art lists (army_art.csv's duel column: HIT, DEATH).

const SuiteData := preload("res://tests/suite_data.gd")

var repo: DataRepository


func before_all() -> void:
	repo = SuiteData.repo()


func test_every_required_situation_has_an_all_row() -> void:
	for situation: String in Map3DSituations.REQUIRED:
		assert_false(Map3DAnimator.row_of(repo.map3d_animation, situation).is_empty(), situation + " has an `all` row")


func test_every_row_is_a_situation_a_resolver_emits() -> void:
	var stances: Array = repo.battle_stances.keys()
	for situation: String in repo.map3d_animation:
		assert_true(Map3DSituations.known(situation, stances), situation + " is emitted by a resolver")
		for row: Dictionary in repo.map3d_animation[situation]:
			assert_true(row["arm"] == "all" or repo.army_art.has(row["arm"]), "%s's arm %s is an army model" % [situation, row["arm"]])
			assert_gt(float(row["blend_s"]), -0.0001, situation + " blends over no negative time")


func test_every_action_is_a_clip_a_model_carries_or_a_kind_its_art_lists() -> void:
	var clips: Dictionary = {}  # model -> its clip names
	var kinds: Dictionary = {}  # model -> its art's duel kinds
	for model: String in repo.army_art:
		kinds[model] = Map3DClipChain.of_column(repo.army_art[model], "duel").keys()
		var path := GameArt.path(GameArt.ARMY_MODELS, model)
		if path == "" or not ResourceLoader.exists(path):
			continue
		var node: Node = (load(path) as PackedScene).instantiate()
		var players := node.find_children("*", "AnimationPlayer", true, false)
		clips[model] = players[0] if not players.is_empty() else null
		if clips[model] != null:
			(clips[model] as Node).get_parent().remove_child(clips[model])
		node.free()
	for situation: String in repo.map3d_animation:
		for row: Dictionary in repo.map3d_animation[situation]:
			var action := String(row["action"])
			var found := false
			for model: String in kinds:
				if row["arm"] != "all" and row["arm"] != model:
					continue
				var player: Variant = clips.get(model)
				if action in kinds[model] or (player != null and Map3DAnimator.clip_named(player, action) != ""):
					found = true
			assert_true(found, "%s's %s is a clip or a clip kind of some model" % [situation, action])
	for player: Variant in clips.values():
		if player != null:
			(player as Node).free()


func test_the_regiment_picks_in_the_old_order() -> void:
	var pick := func(walking: bool, order: String, stance: String, battle: String) -> String:
		return String(Map3DAnimator.pick(repo.map3d_animation, Map3DSituations.regiment(walking, order, stance, battle)).get("action", ""))
	assert_eq(pick.call(true, ArmySystem.ORDER_MARCH, "", "DEFEND"), "MARCH", "walking wins over a battle's pose")
	for action: String in ["ATTACK", "DEFEND", "GARRISON", "MARCH"]:
		assert_eq(pick.call(false, ArmySystem.ORDER_STANDBY, "hold", action), action, "the battle's " + action + " wins over a stance")
	assert_eq(pick.call(false, ArmySystem.ORDER_GARRISON, "", "SECRET"), "GARRISON", "a battle action with no row plays the order's clip")
	assert_eq(pick.call(false, ArmySystem.ORDER_STANDBY, "hold", ""), "DEFEND", "the Hold stance stands in DEFEND")
	assert_eq(pick.call(false, ArmySystem.ORDER_STANDBY, "steady", ""), "STANDBY", "a stance with no row plays its order's clip")


func test_a_row_for_the_arm_wins_over_all() -> void:
	var rows := {"x": [{"situation": "x", "arm": "all", "action": "A", "priority": 1, "blend_s": 0.1},
		{"situation": "x", "arm": "cavalry", "action": "B", "priority": 1, "blend_s": 0.2}]}
	assert_eq(Map3DAnimator.row_of(rows, "x", "cavalry")["action"], "B")
	assert_eq(Map3DAnimator.row_of(rows, "x", "infantry")["action"], "A")
	assert_eq(Map3DAnimator.row_of(rows, "x")["action"], "A")
	assert_eq(Map3DAnimator.pick(rows, ["nothing"]), {}, "no situation with a row: nothing")
