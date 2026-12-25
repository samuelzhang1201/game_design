class_name PoseBand
extends RefCounted
## The pose a beat's change of opinion shows: a row of data/screens/ui/talk_pose_bands.csv.

var pose := ""
var min_change := 0
var max_change := 0


static func of(line: CsvLine) -> PoseBand:
	var out := PoseBand.new()
	out.pose = line.text("pose")
	out.min_change = line.whole("min_change")
	out.max_change = line.whole("max_change")
	return out
