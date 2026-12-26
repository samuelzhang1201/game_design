class_name ActionSignature
extends RefCounted
## A row of data/realm/action_signatures.csv: where a decision stands on the five axes
## (AuthoredPerson.AXES), and which of an order's variants it speaks for. A lost battle and a taken
## town have one too, and are no orders. A `monthly` one moves a councillor at most once in a month:
## what the king does with many orders is one decision to him.

var action_code := ""
var variant := ""            ## "" for every one; "k=v", "delta_pos", "delta_neg", or several joined by "&"
var leaning: Dictionary[String, float] = {}   ## axis -> -100..100
var monthly := false


static func of(line: CsvLine) -> ActionSignature:
	var out := ActionSignature.new()
	out.action_code = line.text("action_code")
	out.variant = line.text("variant")
	out.leaning = leaning_in(line)
	out.monthly = line.flag("monthly")
	return out


## A row's stand on each of the five axes, from the columns named for them.
static func leaning_in(line: CsvLine) -> Dictionary[String, float]:
	var out: Dictionary[String, float] = {}
	for axis: String in AuthoredPerson.AXES:
		out[axis] = line.number(axis)
	return out


func fits(params: Dictionary) -> bool:
	for part in variant.split("&", false):
		if not __holds(part, params):
			return false
	return true


func __holds(part: String, params: Dictionary) -> bool:
	if part == "delta_pos":
		return float(params.get("delta", 0)) > 0.0
	if part == "delta_neg":
		return float(params.get("delta", 0)) < 0.0
	# "k=v": the param's text is v; a whole number matches its integer
	# spelling, so a typed order's 0.0 (JSON) matches "gold=0" as 0 does
	if "=" in part:
		var kv := part.split("=")
		var value: Variant = params.get(kv[0], "")
		if value is float and is_equal_approx(value, roundf(value)):
			value = int(value)
		return str(value) == kv[1]
	return false
