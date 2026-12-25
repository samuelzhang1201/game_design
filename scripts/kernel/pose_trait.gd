class_name PoseTrait
extends RefCounted
## A trait that turns one pose into another: a row of data/screens/ui/talk_pose_traits.csv.

var trait_code := ""
var pose := ""
var becomes := ""


static func of(line: CsvLine) -> PoseTrait:
	var out := PoseTrait.new()
	out.trait_code = line.text("trait_code")
	out.pose = line.text("pose")
	out.becomes = line.text("becomes")
	return out
