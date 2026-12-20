extends GutTest
## The duel's data (spec 2026-11-16-infantry-duel-animation-design.md): which
## clips an arm strikes, blocks, takes a hit and falls with (army_art.csv `duel`)
## and where in each clip the blade meets (`contact`).

const SuiteData := preload("res://tests/suite_data.gd")


func test_duel_columns_parse() -> void:
	var art := {"duel": "STRIKE:ATTACK;SLASH|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH",
		"contact": "ATTACK:0.4;SLASH:0.35;BLOCK:0.3;HIT:0.1"}
	assert_eq(Map3DClipChain.of_column(art, "duel")["STRIKE"], ["ATTACK", "SLASH"])
	assert_eq(Map3DDuel.contact_of(art), {"ATTACK": 0.4, "SLASH": 0.35, "BLOCK": 0.3, "HIT": 0.1})
	assert_eq(Map3DDuel.contact_of({}), {})
	assert_eq(Map3DDuel.contact_of({"contact": "ATTACK|0.4;SLASH:x"}), {}, "a malformed part is skipped")


func test_chains_still_read_through_the_column_parser() -> void:
	assert_eq(Map3DClipChain.of_art({"chains": "ATTACK:ATTACK;SLASH"}), Map3DClipChain.of_column({"chains": "ATTACK:ATTACK;SLASH"}, "chains"))


func test_the_infantry_row_names_the_new_infantrys_clips() -> void:
	var repo: DataRepository = SuiteData.repo()
	var duel := Map3DClipChain.of_column(repo.army_art["infantry"], "duel")
	assert_eq(duel.get("STRIKE"), ["ATTACK", "SLASH", "ATTACK_VAR1"])
	assert_eq(duel.get("BLOCK"), ["BLOCK", "BLOCK_2", "BLOCK_3", "BLOCK_4"])
	assert_eq(duel.get("HIT"), ["HIT", "HIT_2", "HIT_3"])
	assert_eq(duel.get("DEATH"), ["DEATH", "DEATH_2"])
	assert_eq(Map3DClipChain.of_column(repo.army_art["royal"], "duel"), {"HIT": ["HIT"], "DEATH": ["DEATH"]},
		"the king never duels, but an arrow strikes him and he falls with his horse")
	assert_eq(Map3DClipChain.of_column(repo.army_art["cavalry"], "duel").get("DEATH"), ["DEATH"],
		"a lost rider falls with his horse (2026-12-02)")
	assert_eq(Map3DClipChain.of_column(repo.army_art["artillery"], "duel"), {"HIT": ["HIT"], "DEATH": ["DEATH"]},
		"the gun crews never duel, but an arrow strikes them and they fall")


## Every arm that duels has what its row names (2026-12-05, the cavalry: 被击中时就是模型
## 僵硬的移动一下 — a row naming a clip the model lacks leaves him standing frozen): each
## STRIKE, BLOCK, HIT, DEATH and CHEER clip is in the installed model and plays once, each
## STRIKE, BLOCK and HIT has its `contact` share, and each arm that strikes takes a
## blow with a HIT clip of its own.
func test_every_duelling_arm_has_its_rows_clips_installed() -> void:
	var repo: DataRepository = SuiteData.repo()
	for arm: String in ["infantry", "heavy_infantry", "axemen", "militia", "archers", "cavalry"]:
		var art: Dictionary = repo.army_art[arm]
		var kinds := Map3DClipChain.of_column(art, "duel")
		var root := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
		var anim := Map3DUnits.find_anim(root)
		assert_true(Map3DDuel.duels(art, anim), "%s duels" % arm)
		assert_false((kinds.get("HIT", []) as Array).is_empty(), "%s takes a blow with a HIT clip" % arm)
		for kind: String in ["STRIKE", "BLOCK", "HIT", "DEATH", "CHEER"]:
			for clip: String in kinds.get(kind, []):
				assert_eq(Map3DAnimator.clip_named(anim, clip), clip, "%s %s is in the model" % [arm, clip])
				if anim.has_animation(clip):
					assert_eq(anim.get_animation(clip).loop_mode, Animation.LOOP_NONE, "%s %s plays once" % [arm, clip])
				if kind in ["STRIKE", "BLOCK", "HIT"]:
					var share := float(Map3DDuel.contact_of(art).get(clip, -1.0))
					assert_true(share > 0.0 and share < 1.0, "%s %s has its contact share" % [arm, clip])
		root.free()


## Nothing on the map moves a struck figure, so its HIT clips are the whole reaction: every arm a
## blow or an arrow can strike has them installed, each throws the head at least a tenth of the
## figure's height off where the clip began and brings it back, and each plays once. The arms that
## never duel name theirs with no `contact` share, so `Map3DDuel.duels` keeps them out of the fight.
func test_every_arm_that_can_be_struck_shows_it() -> void:
	var repo: DataRepository = SuiteData.repo()
	for arm: String in ["infantry", "heavy_infantry", "axemen", "militia", "archers", "cavalry", "artillery", "royal"]:
		var art: Dictionary = repo.army_art[arm]
		var root := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
		add_child_autofree(root)
		var anim := Map3DUnits.find_anim(root)
		assert_eq(Map3DDuel.duels(art, anim), not arm in ["artillery", "royal"], "%s in the mixed fight" % arm)
		var bones := root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var head := bones.find_bone("head")
		assert_gt(head, -1, "%s has a head bone" % arm)
		var clips: Array = Map3DClipChain.of_column(art, "duel").get("HIT", [])
		assert_false(clips.is_empty(), "%s is struck with a HIT clip" % arm)
		for clip: String in clips:
			assert_true(anim.has_animation(clip), "%s %s is in the model" % [arm, clip])
			var length := anim.get_animation(clip).length
			assert_eq(anim.get_animation(clip).loop_mode, Animation.LOOP_NONE, "%s %s plays once" % [arm, clip])
			anim.play(clip)
			var at := func(t: float) -> Vector3:
				anim.seek(t, true)
				return bones.get_bone_global_pose(head).origin
			var from: Vector3 = at.call(0.0)
			var far := 0.0
			for i in 25:
				far = maxf(far, from.distance_to(at.call(length * i / 24.0)))
			var tall := bones.get_bone_global_rest(head).origin.y
			assert_gt(far / tall, 0.1, "%s %s throws the head (%.3f of its height)" % [arm, clip, far / tall])
			assert_lt(from.distance_to(at.call(length)) / tall, 0.06, "%s %s comes back" % [arm, clip])


## A block is taken on planted feet: the map never moves the man, so in every BLOCK clip of the shield
## arms neither foot travels over the ground by a hundredth of his height, summed from the first frame
## to the last, and both stand where the guard has them, or the blend out of and into it would slide them.
func test_a_blocking_man_stands_on_the_guards_footprints() -> void:
	var repo: DataRepository = SuiteData.repo()
	for arm: String in ["infantry", "heavy_infantry", "axemen", "militia"]:
		var root := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
		add_child_autofree(root)
		var anim := Map3DUnits.find_anim(root)
		var bones := root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var tall := bones.get_bone_global_rest(bones.find_bone("head")).origin.y
		var feet: Array = ["foot.l", "foot.r", "toes_01.l", "toes_01.r"].map(func(bone: String) -> int: return bones.find_bone(bone))
		assert_false(feet.has(-1), "%s has its foot bones" % arm)
		var at := func(clip: String, t: float) -> Array:
			anim.play(clip)
			anim.seek(t, true)
			return feet.map(func(bone: int) -> Vector3: return bones.get_bone_global_pose(bone).origin * Vector3(1, 0, 1))
		var guard: Array = at.call("GARRISON", 0.0)
		for clip: String in Map3DClipChain.of_column(repo.army_art[arm], "duel").get("BLOCK", []):
			var length := anim.get_animation(clip).length
			var last: Array = at.call(clip, 0.0)
			var slid: Array = [0.0, 0.0, 0.0, 0.0]
			for k in feet.size():
				assert_lt((last[k] as Vector3).distance_to(guard[k]) / tall, 0.01, "%s %s starts on the guard's footprints" % [arm, clip])
			for i in range(1, 61):
				var now: Array = at.call(clip, length * i / 60.0)
				for k in feet.size():
					slid[k] += (now[k] as Vector3).distance_to(last[k]) / tall
				last = now
			assert_lt(float(slid.max()), 0.01, "%s %s slides a foot %.3f of his height" % [arm, clip, slid.max()])


## A foot soldier's fall ends on the ground, on its very last frame too: the body lies there until it fades.
func test_a_fallen_foot_soldier_is_down_on_his_last_frame() -> void:
	var repo: DataRepository = SuiteData.repo()
	for arm: String in ["infantry", "heavy_infantry", "axemen", "militia", "archers"]:
		var root := (load("res://scenes/models/units/%s.tscn" % arm) as PackedScene).instantiate() as Node3D
		add_child_autofree(root)
		var anim := Map3DUnits.find_anim(root)
		var bones := root.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
		var head := bones.find_bone("head")
		for clip: String in Map3DClipChain.of_column(repo.army_art[arm], "duel").get("DEATH", []):
			anim.play(clip)
			anim.seek(anim.get_animation(clip).length, true)
			var up := bones.get_bone_global_pose(head).origin.y / bones.get_bone_global_rest(head).origin.y
			assert_lt(up, 0.35, "%s %s ends with the head down (%.2f of its height)" % [arm, clip, up])
