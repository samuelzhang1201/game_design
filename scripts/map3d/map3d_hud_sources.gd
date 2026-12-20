class_name Map3DHudSources
extends RefCounted
## What the 3D map's HUD pieces read beside the context, each from its owner:
## how the map shows itself, the regiments as drawn, the selection, the
## couriers and the order being aimed. The view hands one to Map3DHud.bind.

var mode: Map3DDisplayMode
var units: Map3DLayerUnits
var selection: Map3DSelection
var couriers: Map3DLayerCouriers
var aim: Map3DAim


func _init(p_mode: Map3DDisplayMode, p_units: Map3DLayerUnits, p_selection: Map3DSelection,
		p_couriers: Map3DLayerCouriers, p_aim: Map3DAim) -> void:
	mode = p_mode
	units = p_units
	selection = p_selection
	couriers = p_couriers
	aim = p_aim
