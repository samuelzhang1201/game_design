class_name Map3DSnapshot
extends RefCounted
## What a day of the king and of the camps is on the map (KingMapBridge makes it, Map3DView.apply_snapshot
## hands it on): copies, so no view holds a live record.

## A regiment's camp, and whether the regiment fights.
class Camp:
	extends RefCounted
	var stands := Regiment.Camp.new()
	var under_attack := false

	func _init(p_stands: Regiment.Camp = null, p_under_attack := false) -> void:
		if p_stands != null:
			stands = p_stands
		under_attack = p_under_attack


var king := King.new()  ## not placed: there is none to draw
var king_path: Array = []  ## where the day takes him, whole metres; empty when he stands
var camps: Dictionary[String, Camp] = {}  ## by regiment, those the crown sees
var absolute_day := 0
var day_committed := false  ## the day has moved him already: nothing of it is left to draw


func _init(p_king: King = null, p_path: Array = [], p_day := 0) -> void:
	if p_king != null:
		king = p_king
	king_path = p_path
	absolute_day = p_day
