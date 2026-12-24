class_name Map3DCourierRoad
extends RefCounted
## A courier's ride of one day as the map draws it (Map3DLayerCouriers), world XZ: where he sets out,
## the points he passes today and the road left for the days after. View-only.

var from := Vector2.ZERO
var ahead: Array[Vector2] = []  ## the points he passes today, the last where the day leaves him
var rest: Array[Vector2] = []  ## his road after today
var share := 1.0  ## the share of the day his ride takes
var ends := false  ## today's ride delivers, as the day ends
var key: Array = []  ## what of him it was reckoned from (Map3DLayerCouriers): remade when that changes


func _init(p_from: Vector2, p_ahead: Array[Vector2], p_rest: Array[Vector2]) -> void:
	from = p_from
	ahead = p_ahead
	rest = p_rest


## The metres he rides today.
func length() -> float:
	return Map3DCourierRide.length_along(from, ahead)


## The points at its far end: of the days after, or of today when it ends today.
func tail() -> Array[Vector2]:
	return ahead if rest.is_empty() else rest
