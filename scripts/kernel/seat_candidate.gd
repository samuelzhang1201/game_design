class_name SeatCandidate
extends RefCounted
## Somebody of the court who can be asked to an empty seat: a row of
## data/council/candidates.csv (CouncilSeats).

var candidate := ""        ## a person's id
var seat := ""
var from_tick := 0         ## the first month they can be asked
var requires := ""         ## TriggerDsl
var gold := 0              ## what they ask for their service, beside the order's own cost
var put_forward_by := ""   ## the seat whose minister would have them


static func of(line: CsvLine) -> SeatCandidate:
	var out := SeatCandidate.new()
	out.candidate = line.text("candidate")
	out.seat = line.text("seat")
	out.from_tick = line.whole("from_tick")
	out.requires = line.text("requires")
	out.gold = line.whole("gold")
	out.put_forward_by = line.text("put_forward_by")
	return out
