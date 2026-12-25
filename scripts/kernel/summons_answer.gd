class_name SummonsAnswer
extends RefCounted
## What a house answers a summons with: a row of data/realm/summons_answers.csv (HouseSummons).

var min_score := 0              ## the lowest score that reaches this answer
var answer := ""
var delay_days := 0
var men_permille := 0           ## how much of what was asked it sends


static func of(line: CsvLine) -> SummonsAnswer:
	var out := SummonsAnswer.new()
	out.min_score = line.whole("min_score")
	out.answer = line.text("answer")
	out.delay_days = line.whole("delay_days")
	out.men_permille = line.whole("men_permille")
	return out
