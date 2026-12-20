class_name TalkPose
extends RefCounted
## The pose of the person standing at the talk sheet (#760): one whole picture
## per pose, head to waist, the motion and the face drawn together. A pose is
## derived from the state and the beat, never saved, and the same for the same
## state, so a load shows the face it left.
##
## Who picks it:
## 1. a beat opens with the person speaking (an event's presenter too);
## 2. after the player's answer, the pose authored on the choice row, if one
##    is written (event and chapter choices, the optional `pose` column);
## 3. else the change of their opinion of the crown that the answer actually
##    applied, banded by data/screens/ui/talk_pose_bands.csv;
## 4. then their traits turn it (talk_pose_traits.csv: the wrathful are angry
##    where others are displeased);
## 5. a typed order that changed nothing but by its tone (the model's, ±3) may
##    only make them pleased, displeased or listening: anger and fear come
##    from the kernel's numbers alone, and no trait turns a tone.
##
## The picture of a pose is assets/2D/portraits/cast/full/<id>__<pose>.png; a
## pose with none falls back along talk_poses.csv (angry → displeased →
## listening, scheming → speaking → listening), and listening with none is
## the person's full figure, <id>.png.

const LISTENING := "listening"
const SPEAKING := "speaking"
const PLEASED := "pleased"
const DISPLEASED := "displeased"

## The pose a person shows as their beat opens.
static func opening(data: DataRepository, c: Character) -> String:
	return with_traits(data, c, SPEAKING)

## The pose after the player's answer: `authored` is the choice's own pose
## ("" when none is written); the change is read off the person's opinion log
## from `since` (its size before the answer) to now.
static func after(data: DataRepository, c: Character, since: int, authored := "") -> String:
	if authored != "" and data.talk_poses.has(authored):
		return with_traits(data, c, authored)
	var kernel_change := 0
	var tone_change := 0
	for i in range(clampi(since, 0, c.opinion_log.size()), c.opinion_log.size()):
		var entry: Dictionary = c.opinion_log[i]
		if Msg.key_of(entry["reason"]) == ActionSystem.TONE_REASON:
			tone_change += int(entry["delta"])
		else:
			kernel_change += int(entry["delta"])
	if kernel_change != 0:
		return with_traits(data, c, banded(data, kernel_change))
	if tone_change > 0:
		return PLEASED
	if tone_change < 0:
		return DISPLEASED
	return LISTENING

## The pose a change of opinion shows: the first band row that holds, else
## listening.
static func banded(data: DataRepository, change: int) -> String:
	for band: Dictionary in data.talk_pose_bands:
		if change >= int(band["min_change"]) and change <= int(band["max_change"]):
			return String(band["pose"])
	return LISTENING

## `pose` as the person's traits turn it: the first trait row that holds, once.
static func with_traits(data: DataRepository, c: Character, pose: String) -> String:
	for row: Dictionary in data.talk_pose_traits:
		if String(row["pose"]) == pose and String(row["trait_code"]) in c.traits:
			return String(row["becomes"])
	return pose

## The pose actually drawn for `pose`: the first along its fallback chain for
## which `has_picture` (pose -> bool) holds; listening when none does.
static func resolve(data: DataRepository, pose: String, has_picture: Callable) -> String:
	var seen: Array[String] = []
	var at := pose
	while at != "" and not at in seen:
		if has_picture.call(at):
			return at
		seen.append(at)
		at = String((data.talk_poses.get(at, {}) as Dictionary).get("falls_back_to", ""))
	return LISTENING

## The picture of `id` in `pose`, or null for the full figure.
static func picture_of(id: String, pose: String) -> Texture2D:
	return UiPalette.load_art(CharacterPortrait.FULL_PNG_DIR + "%s__%s.png" % [id, pose])

## {pose, texture}: what to draw for `id` in `pose` — the resolved pose and its
## picture, which for listening without one of its own is the full figure
## (null when the person has no art at all).
static func picture(data: DataRepository, id: String, pose: String) -> Dictionary:
	var drawn := resolve(data, pose, func(p: String) -> bool: return picture_of(id, p) != null)
	var tex := picture_of(id, drawn)
	if tex == null:
		tex = CharacterPortrait.full_texture_for(id)
	return {"pose": drawn, "texture": tex}

## How far the figure stands off its place in `pose` (design px): a bow sinks
## it, a lean moves it toward the king.
static func shift(data: DataRepository, pose: String) -> Vector2:
	return (data.talk_poses.get(pose, {}) as Dictionary).get("shift", Vector2.ZERO)
