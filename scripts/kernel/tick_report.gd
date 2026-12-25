class_name TickReport
extends RefCounted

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

func to_dict() -> Dictionary:
	var sug_dicts: Array = []
	for s in suggestions:
		sug_dicts.append({"seat": s["seat"], "request": s["request"].to_dict(),
			"pitch_key": s["pitch_key"], "tradeoff": s["tradeoff"],
			"source": s.get("source", "concern")})
	return {"tick": tick, "season": season, "year": year,
		"metric_deltas": StateRecord.save_list(metric_deltas),
		"purses": StateRecord.save_table(purses),
		"relationship_deltas": StateRecord.save_list(relationship_deltas),
		"claim_resolutions": claim_resolutions.map(func(r: Claim.Reckoning) -> Dictionary: return r.to_dict()),
		"concerns": concerns.duplicate(true),
		"suggestions": sug_dicts, "outcomes": StateRecord.save_list(outcomes),
		"promise_events": StateRecord.save_list(promise_events), "event": event.to_dict() if event != null else {},
		"status": status, "pending_decision": pending_decision.duplicate(true)}
