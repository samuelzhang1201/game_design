class_name DecisionReply
extends Answer
## How the king's answer to a waiting decision was taken.

const ACCEPTED := "accepted"
## The decision had this answer or another already.
const DUPLICATE := "duplicate"
## No decision waits under that token.
const STALE := "stale"
## A choice that is not offered, or not any more; `error` says why where there is more to say.
const INVALID := "invalid"
## The saved day cannot go on; `error` says why.
const FAILED := "error"

var status := ACCEPTED
## The answered decision's kind; "encounter" is a face-off's notice, which the clock treats apart.
var kind := ""


func _init(p_status := ACCEPTED, p_error: Variant = Msg.ok()) -> void:
	status = p_status
	error = p_error


## The decision has its answer, from now or from before.
func is_ok() -> bool:
	return status in [ACCEPTED, DUPLICATE]


func is_encounter() -> bool:
	return kind == "encounter"
