class_name TrainingGrade
extends WordedRow
## The word a hidden training value shows as: a row of data/army/army_training_grades.csv.

var above := 0   ## it holds for a training over this
var label := ""


static func of(line: CsvLine) -> TrainingGrade:
	var out := TrainingGrade.new()
	out.above = line.whole("above")
	out.label = line.text("label")
	return out


func named() -> Variant:
	return said("label", label)
