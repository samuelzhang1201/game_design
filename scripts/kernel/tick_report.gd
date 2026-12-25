class_name TickReport
extends StateRecord
## What the last month settled and put before the crown: the news of the month, and the
## council's matters until the next one closes (GameState.month_report, null before a
## month closes). The month turn fills it; once closed it is not written.

const ALWAYS: Array[String] = ["tick", "season", "year", "metric_deltas", "purses", "relationship_deltas",
	"concerns", "outcomes", "promise_events", "status"]
const SOMETIMES: Array[String] = ["event", "finished_works", "pending_decision"]
## The month's lines that are the crown's income, by metric: for the treasury the dues less the
## ministers' salaries, and the tolls; for the stores its share less the court's ration.
const INCOME: Dictionary[String, Array] = {
	"treasury": ["world.month.crown_tax", "world.month.salaries", "world.reason.trade_tolls"],
	"grain": ["world.month.crown_civil", "world.month.ration"]}
## Lists whose rows hold what is no record: a suggestion's order, a claim's reckoning.
const BY_HAND: Array[String] = ["suggestions", "claim_resolutions"]

var tick: int = 0
var season: String = ""
var year: int = 1
var metric_deltas: Array[Change.OfMetric] = []
## What each purse gained and paid in the month that closed, day by day: purse -> its lines (Purses).
var purses: Dictionary[String, PurseMonth] = {}
var relationship_deltas: Array[Change.OfRelationship] = []
var claim_resolutions: Array[Claim.Reckoning] = []
var concerns: Array = []
var suggestions: Array = []
var outcomes: Array[OrderOutcome] = []
var promise_events: Array[RoyalPromise] = []
var event: PendingEvent = null   ## the event the month opened, null for none
## Works finished on the day that closed the month: [{cell, building}].
var finished_works: Array = []
var status: String = "complete"
var pending_decision: Dictionary = {}


## What the month that closed brought the crown, from its own lines (INCOME): the treasury's
## before the men's pay, and the stores'. The council's figures are worked out from it whenever
## they are said (ConcernScanner.today).
func income(metric: String) -> int:
	var sum := 0
	for line in metric_deltas:
		if line.metric == metric and Msg.key_of(line.reason) in INCOME[metric]:
			sum += int(line.delta)
	return sum


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _by_hand() -> Array[String]:
	return BY_HAND


func _new_part(_field: String) -> StateRecord:
	return PendingEvent.new()


func to_dict() -> Dictionary:
	var row := super()
	row["suggestions"] = suggestions.map(func(s: Dictionary) -> Dictionary: return {"seat": s["seat"],
		"request": s["request"].to_dict(), "pitch_key": s["pitch_key"], "tradeoff": s["tradeoff"],
		"source": s.get("source", "concern")})
	row["claim_resolutions"] = claim_resolutions.map(func(r: Claim.Reckoning) -> Dictionary: return r.to_dict())
	return row


func read(row: Dictionary) -> void:
	var plain := row.duplicate()
	for key: String in BY_HAND:
		plain.erase(key)
	super(plain)
	suggestions = row.get("suggestions", []).map(func(s: Dictionary) -> Dictionary:
		var suggestion := s.duplicate(true)
		suggestion["request"] = ActionRequest.from_dict(s["request"])
		return suggestion)
	claim_resolutions.assign(row.get("claim_resolutions", []).map(Claim.Reckoning.from_dict))


func clone() -> TickReport:
	var other := super() as TickReport
	other.suggestions = suggestions.duplicate()
	other.claim_resolutions = claim_resolutions.duplicate()
	return other


func fingerprint() -> int:
	return hash([super(), suggestions.size(), claim_resolutions.size()])
