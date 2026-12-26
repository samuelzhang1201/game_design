class_name CouncilDebate
extends StateRecord
## Two ministers who have fallen out over what the king did, until he rules
## (GameState.debate, null when none stands). CouncilDebates opens it and takes it off the
## table; between the two it is not written. How it ended is in the reasons on the two
## opinions and on the tie between them.

const ALWAYS: Array[String] = ["favours", "opposes", "order", "label", "axis", "since_day"]

var favours := ""         ## the minister who approves of what the king did
var opposes := ""         ## the one who does not
var order := ""           ## the order's code; EVENT_CHOICE for an answer given in council
var label: Variant = ""   ## what it is called, a message: the order's name, a decreed law, the king's answer
var axis := ""            ## what set them apart, one of AuthoredPerson.AXES
var since_day := 0        ## the day it broke out, counted from the reign's first


func _always() -> Array[String]:
	return ALWAYS


func has(who: String) -> bool:
	return who in [favours, opposes]


## The one `who` argues with.
func other(who: String) -> String:
	return opposes if who == favours else favours
