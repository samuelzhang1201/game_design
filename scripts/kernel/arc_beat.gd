class_name ArcBeat
extends RefCounted
## What an ended story brings before the council: a row of data/story/arc_beats.csv.

var arc_id := ""     ## a story, or ChapterArcs.ALL for the end of every one
var branch := ""
var from_tick := 0   ## the first month it can come


static func of(line: CsvLine) -> ArcBeat:
	var out := ArcBeat.new()
	out.arc_id = line.text("arc_id")
	out.branch = line.text("branch")
	out.from_tick = line.whole("from_tick")
	return out
