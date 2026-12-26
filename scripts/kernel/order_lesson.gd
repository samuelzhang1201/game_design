class_name OrderLesson
extends RefCounted
## An order a minister explains when it is given for the first time: a row of
## data/council/order_lessons.csv (OrderLessons). Of an order's rows the first that fits it counts.

const LAW := "law"  ## the `param` that names a law: each law with a row of its own is a kind of its own

var lesson := ""  ## its line is the template lesson_<this>
var order := ""   ## the action code
var param := ""   ## what the order must say to be this one, "" for any
var value := ""   ## and what it must say there
var seat := ""    ## who explains it, unless another minister proposed it


static func of(line: CsvLine) -> OrderLesson:
	var out := OrderLesson.new()
	out.lesson = line.text("lesson")
	out.order = line.text("order")
	out.param = line.text("param")
	out.value = line.text("value")
	out.seat = line.text("seat")
	return out


func fits(action_code: String, params: Dictionary) -> bool:
	return order == action_code and (param == "" or str(params.get(param, "")) == value)


## The code under which the story notes when such an order was last given (EventState.last_action_tick).
func kind() -> String:
	return "LAW_" + value if param == LAW else order
