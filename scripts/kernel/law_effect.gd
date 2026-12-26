class_name LawEffect
extends WordedRow
## What a law does while it has a value, or once when it gets it: a row of
## data/realm/law_effects.csv. LawEffects pays them; DevelopmentSystem pays the ones on an axis.

const TIMINGS: Array[String] = ["once", "monthly"]
const PACE := "pace"
const MARK := "morale_mark"
const FLAG := "flag"
## A channel with this prefix moves a development axis, never a metric (DevelopmentSystem.law_drift
## pays it).
const DEV_PREFIX := "dev_"

## Whom a row is paid by: the provinces by their people, the realm by the share of its land men
## under the value, each unit on the value it follows, the realm in full.
const PEOPLE := "people"
const ARMY := "army"
const UNIT := "unit"
const FLAT := "flat"

var law_code := ""
var value := ""        ## the law's value it belongs to; "" in a range law: it is paid for each point
var channel := ""      ## a metric, PACE, MARK, FLAG, or DEV_PREFIX and an axis
var amount := ""       ## DataRepository.amount_of's words; "" for a FLAG
var once := false      ## paid when the value arrives, else every month
var share := ""        ## PEOPLE, ARMY, UNIT or FLAT
var reason := ""


static func of(line: CsvLine) -> LawEffect:
	var out := LawEffect.new()
	out.law_code = line.text("law_code")
	out.value = line.text("value")
	out.channel = line.text("channel")
	out.amount = line.text("amount").strip_edges()
	out.once = line.text("timing") == "once"
	out.share = line.text("share")
	out.reason = line.text("reason")
	if not line.text("timing") in TIMINGS:
		line.wrong("timing", "an effect is paid once or monthly")
	if not out.share in [PEOPLE, ARMY, UNIT, FLAT]:
		line.wrong("share", "\"%s\" is nobody who pays" % out.share)
	return out


## What it is worth under the balance as it stands.
func worth(repo: DataRepository) -> float:
	return repo.amount_of(amount)


## Whether it moves the development axis `axis`, or any axis for "".
func on_axis(axis := "") -> bool:
	return channel.begins_with(DEV_PREFIX) if axis == "" else channel == DEV_PREFIX + axis


func explained() -> Variant:
	return said("reason", reason)
