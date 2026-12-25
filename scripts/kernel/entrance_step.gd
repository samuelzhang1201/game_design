class_name EntranceStep
extends RefCounted
## How a part of the title screen comes in (MainMenu): a row of data/screens/ui/title_entrance.csv.

var node := ""         ## its path in the scene
var kind := ""         ## curtain, fade, lift, ripple or rise
var delay_s := 0.0
var duration_s := 0.0
var lift_px := 0.0     ## from this far below; for a `rise`, per cent of its height
var easing := ""       ## quart or expo
var step_s := 0.0      ## between the children of a `ripple`


static func of(line: CsvLine) -> EntranceStep:
	var out := EntranceStep.new()
	out.node = line.text("node")
	out.kind = line.text("kind")
	out.delay_s = line.number("delay_ms") / 1000.0
	out.duration_s = line.number("duration_ms") / 1000.0
	out.lift_px = line.number("lift_px")
	out.easing = line.text("ease")
	out.step_s = line.number("step_ms") / 1000.0
	return out
