class_name BranchRule
extends RefCounted
## One way a fork of the chapter can go: a row of data/story/chapter_branches.csv. The first of a
## branch's rules that holds is taken. A branch is read by the `branch:` op of an answer; one named
## as a beat is read when that beat opens (EventSystem.__scene_of), its `ticks` 0.

var branch_id := ""
var order := 0
var requires := ""   ## TriggerDsl
var event_id := ""   ## the beat it opens, "" for none
var ticks := 0       ## the months until it opens


static func of(line: CsvLine) -> BranchRule:
	var out := BranchRule.new()
	out.branch_id = line.text("branch_id")
	out.order = line.whole("order")
	out.requires = line.text("requires")
	out.event_id = line.text("event_id")
	out.ticks = line.whole("ticks")
	return out
