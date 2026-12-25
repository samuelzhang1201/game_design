class_name CouncilSeat
extends WordedRow
## A seat of the council: a row of data/council/council_seats.csv.

var seat_code := ""
var label := ""
var primary_skill := ""                ## the skill its holder is judged by
var advises_on: Array[String] = []     ## the orders its holder may speak for
var topics: Array[String] = []         ## the words that send a question to its holder
var salary_gold := 0
var capacity_per_skill := 0.0          ## what a point of the holder's skill adds to the crown's capacity
var presents_events := false


static func of(line: CsvLine) -> CouncilSeat:
	var out := CouncilSeat.new()
	out.seat_code = line.text("seat_code")
	out.label = line.text("label")
	out.primary_skill = line.text("primary_skill")
	out.advises_on = line.parts("advises_on")
	out.topics = line.parts("topics")
	out.salary_gold = line.whole("salary_gold")
	out.capacity_per_skill = line.number("capacity_bonus_per_skill")
	out.presents_events = line.flag("presents_events")
	return out


func named() -> Variant:
	return said("label", label)
