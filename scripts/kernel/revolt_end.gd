class_name RevoltEnd
extends RefCounted
## A line at which a revolt is over by itself: a row of data/council/revolt_ends.csv (Revolts), asked
## in the file's order.

var end_code := ""   ## why, for the player: the message `revolt.reason.<end_code>`
var verdict := ""    ## Revolt.WON or LOST
var requires := ""   ## TriggerDsl


static func of(line: CsvLine) -> RevoltEnd:
	var out := RevoltEnd.new()
	out.end_code = line.text("end_code")
	out.verdict = line.text("verdict")
	out.requires = line.text("requires")
	return out
