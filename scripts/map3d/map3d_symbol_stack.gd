class_name Map3DSymbolStack
extends RefCounted
## Far symbols that stand together (Map3DUnitStacks.group), on the ground of the one that leads.

var lead: Map3DSymbolPoint
var members: Array[Map3DSymbolPoint] = []  ## in order, the lead first


func _init(p_lead: Map3DSymbolPoint) -> void:
	lead = p_lead
	members.append(p_lead)


## Every member's code, in order.
func codes() -> Array[String]:
	var out: Array[String] = []
	for member in members:
		out.append(member.code)
	return out
