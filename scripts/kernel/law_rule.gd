class_name LawRule
extends WordedRow
## A law the crown may decree: a row of data/realm/laws.csv. What was decreed and what each place
## follows are the state's (LawSystem). A value is always a String, a range's in digits.

const RANGE := "range"
const TOGGLE := "toggle"
const CHOICE := "choice"

var law_code := ""
var label := ""
var tab := ""                       ## the page of the laws' screen: economy, politics or military
var group := ""                     ## the title it stands under on its page, or ""
var kind := ""                      ## RANGE, TOGGLE or CHOICE
var options: Array[String] = []     ## a toggle's or a choice's values, in order; none for a range
var lowest := 0                     ## a range's ends
var highest := 0
var default_value := ""             ## what a place no decree has reached follows
var for_camps := false              ## it binds camps and units in the field, else provinces
var gold_cost := 0
var cooldown_ticks := 0
var cost_ops := ""                  ## EventEffects ops, paid with a decree that changes the law


static func of(line: CsvLine) -> LawRule:
	var out := LawRule.new()
	out.law_code = line.text("law_code")
	out.label = line.text("label")
	out.tab = line.text("tab")
	out.group = line.text("group")
	out.kind = line.text("kind")
	out.default_value = line.text("default")
	out.for_camps = line.text("scope") == "camp"
	out.gold_cost = line.whole("gold_cost")
	out.cooldown_ticks = line.whole("cooldown_ticks")
	out.cost_ops = line.text("cost_ops")
	var values := line.parts("values")
	if out.kind == RANGE and values.size() == 2 and values[0].is_valid_int() and values[1].is_valid_int():
		out.lowest = int(values[0])
		out.highest = int(values[1])
	elif out.kind == TOGGLE or out.kind == CHOICE:
		out.options = values
	else:
		line.wrong("kind", "a law is a range of two whole numbers, a toggle or a choice")
	if not out.for_camps and line.text("scope") != "province":
		line.wrong("scope", "a law binds a province or a camp")
	if not out.allows(out.default_value):
		line.wrong("default", "\"%s\" is no value of the law" % out.default_value)
	return out


func named() -> Variant:
	return said("label", label)


func is_range() -> bool:
	return kind == RANGE


func allows(value: String) -> bool:
	if is_range():
		return value.is_valid_int() and int(value) >= lowest and int(value) <= highest
	return value in options


## A range's value nearest to `level`.
func nearest(level: int) -> String:
	return str(clampi(level, lowest, highest))


## Every value the law can have, in order.
func values() -> Array[String]:
	if not is_range():
		return options
	var out: Array[String] = []
	for level in range(lowest, highest + 1):
		out.append(str(level))
	return out
