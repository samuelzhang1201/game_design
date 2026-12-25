class_name Statement
extends StateRecord
## Something that can be said of the realm, true or not: what a fact holds (KnownFact) and what a claim
## asserts (Claim). Its fields lie in the row of the record that holds it. Never written again.

const ALWAYS: Array[String] = ["claim_type", "subject", "text", "truth"]
const SOMETIMES: Array[String] = ["magnitude"]

var claim_type := ""  ## what it is about: army_size, grain, loyalty, …
var subject := ""  ## whom or what it speaks of: a realm, a province, a person
var text := ""
## The kernel's own knowledge of it. Never shown to a model or a player.
var truth := true
var magnitude := 0.0  ## its size where it names a number, 0 for none (WorldRules)


func _init(p_claim_type := "", p_subject := "", p_text := "", p_truth := true, p_magnitude := 0.0) -> void:
	claim_type = p_claim_type
	subject = p_subject
	text = p_text
	truth = p_truth
	magnitude = p_magnitude


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


## Whether both speak of the same thing, whatever they say of it.
func is_about_same(other: Statement) -> bool:
	return claim_type == other.claim_type and subject == other.subject
