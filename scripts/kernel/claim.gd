class_name Claim
extends StateRecord
## One thing said to one person, with what they made of it: a row of GameState.claims (ClaimLedger
## records and reckons them). A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const OPEN := "open"  ## believed, and reality has not caught up with it
const DISBELIEVED := "disbelieved"
const KEPT := "kept"  ## it was true
const CAUGHT := "caught"

const ALWAYS: Array[String] = ["claimant", "listener", "belief", "tick", "status", "fact_code"]
const FLAT: Array[String] = ["said"]

var claimant := ""
var listener := ""
var said := Statement.new()
var belief := 0.0  ## 0..100
var tick := 0
var status := OPEN
var fact_code := ""  ## the fact it became for the listener; "" for one not believed


func _always() -> Array[String]:
	return ALWAYS


func _flat() -> Array[String]:
	return FLAT


func _new_part(_field: String) -> StateRecord:
	return Statement.new()


## An older save says beside the status whether it was believed.
func read(d: Dictionary) -> void:
	var row := d.duplicate()
	row.erase("believed")
	super(row)


func is_open() -> bool:
	return status == OPEN


func was_believed() -> bool:
	return status != DISBELIEVED


func settle() -> void:
	touch()
	status = KEPT if said.truth else CAUGHT


## What the reckoning made of a claim, for the month's report.
class Reckoning:
	extends RefCounted

	var claim: Claim
	var trust_delta := 0.0  ## what the listener's trust in the claimant moved by
	var betrayal := ""  ## the fact a caught lie became, by its code; "" for a claim kept


	func to_dict() -> Dictionary:
		return {"claim": claim.to_dict(), "status": claim.status, "trust_delta": trust_delta, "betrayal_fact": betrayal}

	static func from_dict(d: Dictionary) -> Reckoning:
		var r := Reckoning.new()
		r.claim = Claim.new()
		r.claim.read(d["claim"])
		r.trust_delta = float(d["trust_delta"])
		r.betrayal = String(d["betrayal_fact"])
		return r
