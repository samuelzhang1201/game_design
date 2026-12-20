extends GutTest
## TalkPose: the pose of the person at the talk sheet, derived from the beat
## and what the answer applied (#760), and the picture it falls back to.
const SuiteData := preload("res://tests/suite_data.gd")

const POSES := ["listening", "speaking", "pleased", "displeased", "angry", "afraid", "scheming"]

var data: DataRepository

func before_each() -> void:
	data = SuiteData.repo()

func _person(traits: Array = []) -> Character:
	var c := Character.new()
	c.id = "char_test"
	c.traits = traits
	return c

func test_the_seven_poses_are_the_table() -> void:
	var codes: Array = data.talk_poses.keys()
	codes.sort()
	var want := POSES.duplicate()
	want.sort()
	assert_eq(codes, want)

func test_every_chain_ends_at_listening() -> void:
	for pose: String in data.talk_poses:
		var seen: Array = []
		var at := pose
		while at != "":
			assert_false(at in seen, "%s's fallback runs in a circle" % pose)
			assert_true(data.talk_poses.has(at), "%s falls back to an unknown pose %s" % [pose, at])
			seen.append(at)
			at = String(data.talk_poses[at]["falls_back_to"])
		assert_eq(String(seen[-1]), "listening", "%s ends at listening" % pose)

func test_the_bands_and_traits_name_known_poses_and_traits() -> void:
	for band: Dictionary in data.talk_pose_bands:
		assert_true(data.talk_poses.has(String(band["pose"])), String(band["pose"]))
		assert_lte(int(band["min_change"]), int(band["max_change"]))
	var traits := {}
	for line: String in FileAccess.get_file_as_string("res://data/council/character_traits.csv").split("\n").slice(1):
		if line != "":
			traits[line.get_slice(",", 0)] = true
	for row: Dictionary in data.talk_pose_traits:
		assert_true(traits.has(String(row["trait_code"])), String(row["trait_code"]))
		assert_true(data.talk_poses.has(String(row["pose"])), String(row["pose"]))
		assert_true(data.talk_poses.has(String(row["becomes"])), String(row["becomes"]))

## A pose authored on an event or chapter choice is one of the seven.
func test_authored_poses_are_known() -> void:
	var unknown: Array = []
	for row: Dictionary in data.event_choices_all():
		var pose := String(row.get("pose", ""))
		if pose != "" and not data.talk_poses.has(pose):
			unknown.append("%s/%s: %s" % [row["event_id"], row["choice_id"], pose])
	assert_eq(unknown, [])

func test_a_beat_opens_with_them_speaking_and_a_schemer_aside() -> void:
	assert_eq(TalkPose.opening(data, _person()), "speaking")
	assert_eq(TalkPose.opening(data, _person(["schemer"])), "scheming")

func test_the_change_applied_is_banded() -> void:
	var c := _person()
	assert_eq(TalkPose.after(data, c, 0), "listening", "nothing changed")
	c.change_opinion(-2, Msg.make("opinion.reason.test"), 1)
	assert_eq(TalkPose.after(data, c, 0), "displeased")
	c.change_opinion(-9, Msg.make("opinion.reason.test"), 1)
	assert_eq(TalkPose.after(data, c, 0), "angry", "the whole beat's change: -11")
	assert_eq(TalkPose.after(data, c, 1), "angry", "the answer's own change: -9")
	var d := _person()
	d.change_opinion(3, Msg.make("opinion.reason.test"), 1)
	assert_eq(TalkPose.after(data, d, 0), "pleased")

## Only what the answer applied counts: changes before `since` are the past.
func test_only_the_answers_own_changes_count() -> void:
	var c := _person()
	c.change_opinion(-20, Msg.make("opinion.reason.test"), 1)
	assert_eq(TalkPose.after(data, c, c.opinion_log.size()), "listening")

func test_the_wrathful_are_angry_where_others_are_displeased() -> void:
	var c := _person(["wrathful"])
	c.change_opinion(-2, Msg.make("opinion.reason.test"), 1)
	assert_eq(TalkPose.after(data, c, 0), "angry")

func test_an_authored_pose_comes_first() -> void:
	var c := _person()
	c.change_opinion(5, Msg.make("opinion.reason.test"), 1)
	assert_eq(TalkPose.after(data, c, 0, "afraid"), "afraid")
	assert_eq(TalkPose.after(data, c, 0, "no_such_pose"), "pleased", "an unknown code is not a pose")
	assert_eq(TalkPose.after(data, _person(["wrathful"]), 0, "displeased"), "angry",
		"traits turn an authored pose too")

## The model's tone may only please or displease: anger and fear come from the
## kernel's numbers, and no trait turns a tone.
func test_a_tone_only_pleases_or_displeases() -> void:
	var c := _person(["wrathful"])
	c.change_opinion(-3, Msg.make(ActionSystem.TONE_REASON, {"tone": "threatening"}), 1)
	assert_eq(TalkPose.after(data, c, 0), "displeased")
	var d := _person()
	d.change_opinion(2, Msg.make(ActionSystem.TONE_REASON, {"tone": "respectful"}), 1)
	assert_eq(TalkPose.after(data, d, 0), "pleased")
	# the kernel's own change, beside a tone, decides
	d.change_opinion(-9, Msg.make("opinion.reason.test"), 1)
	assert_eq(TalkPose.after(data, d, 0), "angry")

func test_a_missing_picture_falls_back() -> void:
	var has := func(want: Array) -> Callable:
		return func(p: String) -> bool: return p in want
	assert_eq(TalkPose.resolve(data, "angry", has.call(["angry"])), "angry")
	assert_eq(TalkPose.resolve(data, "angry", has.call(["displeased"])), "displeased")
	assert_eq(TalkPose.resolve(data, "angry", has.call([])), "listening")
	assert_eq(TalkPose.resolve(data, "afraid", has.call(["displeased", "speaking"])), "listening")
	assert_eq(TalkPose.resolve(data, "scheming", has.call(["speaking"])), "speaking")
	assert_eq(TalkPose.resolve(data, "scheming", has.call([])), "listening")

## With no pose pictures installed, every pose draws the person's full figure.
func test_listening_without_its_own_picture_is_the_full_figure() -> void:
	var pic := TalkPose.picture(data, "char_marshal", "angry")
	assert_eq(String(pic["pose"]), "listening")
	assert_eq(pic["texture"], CharacterPortrait.full_texture_for("char_marshal"))
	assert_null(TalkPose.picture(data, "nobody_at_all", "speaking")["texture"])

func test_a_bow_sinks_and_a_lean_comes_in() -> void:
	assert_gt(TalkPose.shift(data, "pleased").y, 0.0)
	assert_gt(TalkPose.shift(data, "angry").x, 0.0)
	assert_eq(TalkPose.shift(data, "listening"), Vector2.ZERO)
