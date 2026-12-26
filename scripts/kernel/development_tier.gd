class_name DevelopmentTier
extends RefCounted
## A step of a development axis: a row of data/realm/development_axes.csv. A realm rises to it at
## `min_score` and falls from it once its score is `hysteresis` below that.

const AXES: Array = ["renaissance", "chivalry"]

var axis := ""
var tier := 0
var min_score := 0
var hysteresis := 0


static func of(line: CsvLine) -> DevelopmentTier:
	var out := DevelopmentTier.new()
	out.axis = line.text("axis")
	out.tier = line.whole("tier")
	out.min_score = line.whole("min_score")
	out.hysteresis = line.whole("hysteresis")
	return out


## What `development_log` calls a realm's score on an axis.
static func path_of(realm: String, on_axis: String) -> String:
	return realm + "." + on_axis
