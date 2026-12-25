class_name BlockPlace
extends RefCounted
## Where one figure of a battle's block stands in it: a row of data/screens/map3d/tactic_places.csv,
## or a place in the plain block of files and ranks (Map3DBlock.place_of).

var file := 0       ## who steps up behind whom
var rank := 0       ## 0 the front
var across := 0.0   ## files' rooms to the unit's right of the block's middle
var back := 0.0     ## ranks' rooms behind its front rank
var turn_deg := 0   ## how far he looks to the right of the way the block looks


static func of(line: CsvLine) -> BlockPlace:
	var out := BlockPlace.new()
	out.file = line.whole("file")
	out.rank = line.whole("rank")
	out.across = line.number("across")
	out.back = line.number("back")
	out.turn_deg = line.whole("turn_deg")
	return out
