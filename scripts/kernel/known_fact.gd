class_name KnownFact
extends StateRecord
## One fact and who knows it: a row of GameState.knowledge by its code (KnowledgeBase finds, adds
## and teaches them). A secret is one fact with few who know it, never a copy per person. A
## StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).
##
## What it says is saved with it, not read back from data/intel/facts.csv: the reckoning
## (ClaimLedger) makes facts that no table holds.

const SECRET := "secret"
const RUMOUR := "rumor"

const ALWAYS: Array[String] = ["kind", "source", "credibility"]
const FLAT: Array[String] = ["said"]

var kind := SECRET  ## public, secret, rumor or common_sense
var said := Statement.new()
## Who planted it by a claim; "" for an authored fact and for one that came by no speaker. It tells
## an independent way to the truth from a speaker who bears himself out.
var source := ""
## Who knows it, and how firmly each holds it, 0..100.
var credibility: Dictionary[String, float] = {}


func _init(p_kind := SECRET, p_said := Statement.new(), p_source := "") -> void:
	kind = p_kind
	said = p_said
	source = p_source


func _always() -> Array[String]:
	return ALWAYS


func _flat() -> Array[String]:
	return FLAT


func _new_part(_field: String) -> StateRecord:
	return Statement.new()


## An older save names who knows it in a list of its own, `knowers`.
func read(d: Dictionary) -> void:
	var row := d.duplicate()
	row.erase("knowers")
	if d.has("knowers"):
		var firmness: Dictionary = d.get("credibility", {})
		var held := {}
		for id: String in d["knowers"]:
			held[id] = firmness.get(id, 0.0)
		row["credibility"] = held
	super(row)


func is_known_to(id: String) -> bool:
	return credibility.has(id)


func learn(id: String, firmness: float) -> void:
	touch()
	credibility[id] = clampf(firmness, 0.0, 100.0)


func unlearn(id: String) -> void:
	touch()
	credibility.erase(id)
