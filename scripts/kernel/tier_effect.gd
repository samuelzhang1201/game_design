class_name TierEffect
extends WordedRow
## What a development tier does to the realm that stands on it: a row of
## data/realm/development_tier_effects.csv. DevelopmentSystem pays them.

const TIMINGS: Array[String] = ["monthly", "permanent"]

var axis := ""
var tier := 0
var channel := ""      ## a metric, paid monthly, or one of DevelopmentSystem's own
var target := ""       ## the arm, the flag or the unlocked thing it is about; "" for the rest
var amount := ""       ## LawEffects.amount_of's words
var monthly := false   ## a line of the month's ledger, else in force while the tier stands
var reason := ""


static func of(line: CsvLine) -> TierEffect:
	var out := TierEffect.new()
	out.axis = line.text("axis")
	out.tier = line.whole("tier")
	out.channel = line.text("channel")
	out.target = line.text("target")
	out.amount = line.text("amount")
	out.monthly = line.text("timing") == "monthly"
	out.reason = line.text("reason")
	if not line.text("timing") in TIMINGS:
		line.wrong("timing", "an effect is monthly or permanent")
	return out


## What it is worth under the balance as it stands.
func worth(repo: DataRepository) -> float:
	return LawEffects.amount_of(repo, amount)


func explained() -> Variant:
	return said("reason", reason)
