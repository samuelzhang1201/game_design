extends GutTest
## Map3DAnimator is the one place the 3D map starts a clip (#739): no other
## script under scripts/map3d/ calls `play`, `seek` or `stop` on an
## AnimationPlayer. The scan knows a player by its name's declared type
## (`anim: AnimationPlayer`, a parameter or a loop variable alike), by a cast
## (`(x as AnimationPlayer).play(`), by a duel figure's `["anim"]` and by a
## piece's `build.anims[i]`. Audio players and other nodes are untouched.

const ROOT := "res://scripts/map3d"
const ANIMATOR := "res://scripts/map3d/map3d_animator.gd"
const CALLS := "(?:play|play_backwards|seek|stop|queue|advance)"


static func _scripts_under(dir: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir)
	if d == null:
		return
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.append(dir + "/" + f)
	for sub in d.get_directories():
		_scripts_under(dir + "/" + sub, out)


## The line with its comment cut off.
static func _code_of(line: String) -> String:
	var hash_at := line.find("#")
	return line if hash_at < 0 else line.substr(0, hash_at)


## Every line of `text` that drives an AnimationPlayer by hand, as "line: code".
static func offences(text: String) -> Array:
	var names: Dictionary = {}
	for m in RegEx.create_from_string("\\b([A-Za-z_]\\w*)\\s*:\\s*AnimationPlayer\\b").search_all(text):
		names[m.get_string(1)] = true
	var parts: Array = ["as AnimationPlayer\\)", "\\[\"anims?\"\\](?:\\[[^\\]]*\\])?\\)?", "\\.build\\.anims\\[[^\\]]*\\]\\)?"]
	if not names.is_empty():
		parts.append("(?<![\\w.])(?:%s)" % "|".join(names.keys()))
	var call_re := RegEx.create_from_string("(?:%s)\\.%s\\(" % ["|".join(parts), CALLS])
	var out: Array = []
	var n := 0
	for line in text.split("\n"):
		n += 1
		if call_re.search(_code_of(line)) != null:
			out.append("%d: %s" % [n, line.strip_edges()])
	return out


func test_the_scan_sees_each_way_a_player_is_named() -> void:
	var text := "\n".join([
		"func a(anim: AnimationPlayer, sound: AudioStreamPlayer3D) -> void:",
		"\tanim.play(\"MARCH\", 0.2)",
		"\tsound.play()",
		"\t(f[\"anim\"] as AnimationPlayer).seek(0.0, true)",
		"\tpiece[\"anim\"].stop()",
		"\tpiece.build.anims[0].play(\"MARCH\")",
		"\tMap3DAnimator.play(anim, \"MARCH\", 0.2)  # anim.play(...) in a comment",
	])
	assert_eq(offences(text).size(), 4, "a typed name, a cast and a piece's players are caught; audio, the animator and comments are not")


func test_no_map3d_script_plays_a_clip_but_the_animator() -> void:
	var paths := PackedStringArray()
	_scripts_under(ROOT, paths)
	assert_gt(paths.size(), 50, "the map scripts are found")
	var found: Array = []
	for path in paths:
		if path == ANIMATOR:
			continue
		for o: String in offences(FileAccess.get_file_as_string(path)):
			found.append("%s:%s" % [path.trim_prefix("res://"), o])
	assert_eq(found, [], "start the clip through Map3DAnimator")


func test_play_from_starts_at_the_share_of_the_clip() -> void:
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	var clip := Animation.new()
	clip.length = 2.0
	lib.add_animation("Rig|MARCH", clip)
	anim.add_animation_library("", lib)
	add_child_autofree(anim)
	assert_eq(Map3DAnimator.clip_named(anim, "MARCH"), "Rig|MARCH", "a clip answers to the action its name ends with")
	assert_eq(Map3DAnimator.clip_named(anim, "ATTACK"), "", "an action with no clip and no stand-in has none")
	Map3DAnimator.play_from(anim, "Rig|MARCH", 0.0, 0.25)
	assert_eq(anim.current_animation, "Rig|MARCH")
	assert_almost_eq(anim.current_animation_position, 0.5, 0.001, "a quarter of a two-second clip")
	Map3DAnimator.pose(anim, "Rig|MARCH", 1.5)
	assert_false(anim.is_playing(), "a pose leaves the player stopped")
