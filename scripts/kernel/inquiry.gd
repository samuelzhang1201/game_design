class_name Inquiry
extends StateRecord
## The one person the Spymaster is looking into, and the day his letter comes (GameState.inquiry,
## null when he looks into nobody). Inquiries opens it and takes it off; between the two it is not
## written. Nothing of the answer is in it: the dice are thrown when the letter is written.

const ALWAYS: Array[String] = ["who", "due_day"]

var who := ""      ## a character id
var due_day := 0   ## counted from the reign's first


func _always() -> Array[String]:
	return ALWAYS


static func of(p_who: String, p_due_day: int) -> Inquiry:
	var inquiry := Inquiry.new()
	inquiry.who = p_who
	inquiry.due_day = p_due_day
	return inquiry
