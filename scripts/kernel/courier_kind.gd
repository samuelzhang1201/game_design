class_name CourierKind
extends RefCounted
## A kind of rider: a row of data/intel/courier_kinds.csv.

## The kinds the kernel itself sends.
const ORDINARY := "ordinary"
const SECRET := "secret"
const SPY := "spy"
const KING_REPORT := "king_report"

var kind := ""
var speed_permille := 1000   ## of courier_base_km_per_day
var fee_gold := 0
var offered := false         ## the crown can choose it


static func of(line: CsvLine) -> CourierKind:
	var out := CourierKind.new()
	out.kind = line.text("kind")
	out.speed_permille = line.whole("speed_permille")
	out.fee_gold = line.whole("fee_gold")
	out.offered = line.flag("offered")
	return out
