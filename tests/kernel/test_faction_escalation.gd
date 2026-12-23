extends GutTest
## data/council/faction_escalation.csv against the story's calendar
## (docs/design/PROLOGUE_ACTS.md §7.3). A stage's dwell is the fewest months a
## faction stands at it, so the dwells alone give the earliest month of each
## stage, whatever the faction's power.

const FOUNDED := 13   # C0-20, the first month of Act II (§3.3)
const NOT_BEFORE := {"petition": 15, "obstruction": 18, "conspiracy": 25, "open_revolt": 28}

var stages: Array[Dictionary] = []


func before_all() -> void:
	stages = DataCsv.parse_csv(DataCsv.table_path("res://data", "faction_escalation"),
		["stage", "stage_code", "min_ticks_at_stage", "escalates_to"])


## Stage code -> the earliest month a faction founded at `start` reaches it.
func __earliest(start: String) -> Dictionary:
	var out := {}
	var month := FOUNDED
	var at := start
	for row: Dictionary in stages:
		if String(row["stage_code"]) == at:
			out[at] = month
			month += int(row["min_ticks_at_stage"])
			at = String(row["escalates_to"])
	return out


func test_a_faction_founded_grumbling_keeps_every_window() -> void:
	var earliest := __earliest("grumbling")
	for stage: String in NOT_BEFORE:
		assert_gte(int(earliest.get(stage, 0)), int(NOT_BEFORE[stage]), stage)


## The Empty Winter (C0-16) founds the faction at petition; its demand is
## C0-23's to voice, which has a window of its own.
func test_a_faction_founded_at_petition_keeps_the_later_windows() -> void:
	var earliest := __earliest("petition")
	for stage: String in ["obstruction", "conspiracy", "open_revolt"]:
		assert_gte(int(earliest.get(stage, 0)), int(NOT_BEFORE[stage]), stage)


## From month 33 the story forces the move (§5.2), so a faction the king never
## answers must be able to revolt before it is forced to.
func test_an_unanswered_faction_can_revolt_before_the_forced_escalation() -> void:
	assert_lt(int(__earliest("grumbling")["open_revolt"]), 33)
