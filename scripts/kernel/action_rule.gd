class_name ActionRule
extends WordedRow
## An order the crown can give: a row of data/council/policy_actions_court_additions.csv or
## data/realm/policy_actions_domain.csv. What it always costs is its OrderCost, what the council
## thinks of it its ActionSignature: both tables also hold codes that are no order.

## gold cost formula name -> balance key
const PRICES: Dictionary[String, String] = {
	"levy_cost": "levy_cost", "build_cost": "build_cost", "spy_cost": "spy_cost",
	"formula_reward_cost": "reward_gold_cost",
}

var action_code := ""
var label := ""
var on_character := false    ## its target is a person
var price_key := ""          ## the balance value it costs in gold; "" for none
var cooldown_ticks := 0
var personal := false        ## any courtier offers it, whatever his seat
var notes := ""              ## what the model is told of it


static func of(line: CsvLine) -> ActionRule:
	var out := ActionRule.new()
	out.action_code = line.text("action_code")
	out.label = line.text("label")
	out.on_character = line.text("target_type") == "character"
	out.price_key = PRICES.get(line.text("gold_cost_formula"), "")   # a formula with no key here adds nothing
	out.cooldown_ticks = line.whole("cooldown_ticks")
	out.notes = line.text("notes")
	return out


func named() -> Variant:
	return said("label", label)


func gold_cost(data: DataRepository) -> float:
	return data.bal(price_key) if price_key != "" else 0.0
