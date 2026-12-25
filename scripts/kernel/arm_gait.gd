class_name ArmGait
extends RefCounted
## How the figures of an arm stop, start, stand and turn on the 3D map: a row of
## data/army/unit_locomotion.csv, read by Map3DLocomotionPolicy.

var arm := ""
var march_stop_phases: Array[float] = []    ## the phases of its MARCH clip it may stop at
var march_start_phases: Array[float] = []
var hold_clip := ""                         ## the clip it is held in
var hold_phases: Array[float] = []
var provider := ""                          ## the script that poses its turn (Map3DPivotProvider)
var plan := ""                              ## that provider's file for the arm


static func of(line: CsvLine) -> ArmGait:
	var out := ArmGait.new()
	out.arm = line.text("arm")
	out.march_stop_phases = __phases(line, "march_stop_phases")
	out.march_start_phases = __phases(line, "march_start_phases")
	out.hold_clip = line.text("hold_clip")
	out.hold_phases = __phases(line, "hold_phases")
	out.provider = "res://" + line.text("provider")
	out.plan = "res://" + line.text("plan")
	return out


static func __phases(line: CsvLine, column: String) -> Array[float]:
	var out: Array[float] = []
	for cell: String in line.text(column).split(";", false):
		if not cell.is_valid_float():
			line.wrong(column, "\"%s\" is no phase" % cell)
		out.append(cell.to_float())
	return out
