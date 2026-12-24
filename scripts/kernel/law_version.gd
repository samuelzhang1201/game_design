class_name LawVersion
extends StateRecord
## A law as somebody follows it: its value, and the number of the decree that brought it. What a
## province, a camp or a unit follows (LawsHeld), what a foreign column was told
## (Regiment.received_laws), and the decree itself (LawDecree). A newer one replaces it; it is
## never edited in place. A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const ALWAYS: Array[String] = ["value", "decree_id"]

var value := ""  ## "on", a choice's name, a range's digits
var decree_id := 0  ## 0: the law as the reign began


func _init(p_value := "", p_decree_id := 0) -> void:
	value = p_value
	decree_id = p_decree_id


func _always() -> Array[String]:
	return ALWAYS


func same_as(other: LawVersion) -> bool:
	return other != null and value == other.value and decree_id == other.decree_id
