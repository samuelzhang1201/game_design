class_name PoseRule
extends RefCounted
## A pose of the talk sheet: a row of data/screens/ui/talk_poses.csv (TalkPose).

var pose := ""
var falls_back_to := ""         ## the pose drawn when a person has no picture of this one, "" for listening
var shift := Vector2.ZERO       ## how far the figure stands off its place, design px


static func of(line: CsvLine) -> PoseRule:
	var out := PoseRule.new()
	out.pose = line.text("pose")
	out.falls_back_to = line.text("falls_back_to")
	out.shift = line.point("shift_x_px", "shift_y_px")
	return out
