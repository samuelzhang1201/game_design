class_name Map3DAim
extends RefCounted
## The order being aimed on a map view: the march an ArmyOrderMenu is laying
## out, and the supply point it is picking. Both map views own one (the 3D
## map's `Map3DView.aim`, the WAR ROOM's `WarRoomView.aim`) and redraw from
## it; the order menus write it. Each group of fields says when it changed.

## `aiming` turned on or off; `was` is the value before.
signal aiming_changed(was: bool)
## The aimed regiment changed.
signal code_changed
## The aimed march's end, waypoints or group changed.
signal route_changed
## The supply pick's towns, chosen town or road changed.
signal supply_changed

## While an order is aimed: a left click only says where it landed.
var aiming := false:
	set(v):
		if v == aiming:
			return
		var was := aiming
		aiming = v
		aiming_changed.emit(was)
## The regiment whose march is aimed ("" none): the HUD's ruler runs from its piece.
var code := "":
	set(v):
		code = v
		code_changed.emit()
## The aimed march's end, pack px, while its confirm stands; else (-1, -1).
var dest := Vector2(-1, -1):
	set(v):
		dest = v
		route_changed.emit()
## The aimed march's waypoints, pack px (a drag on the line bends them).
var waypoints := PackedVector2Array():
	set(v):
		waypoints = v
		route_changed.emit()
## The other regiments of a march drawn for several: code -> waypoints, pack px
## (the lead's are `waypoints`).
var group: Dictionary[String, PackedVector2Array] = {}:
	set(v):
		group = v
		route_changed.emit()
## Where each unit of a march of several will stand: code -> pack px (ArmyAbreast). Empty for one
## unit and for a march to a town.
var places: Dictionary[String, Vector2] = {}:
	set(v):
		places = v
		route_changed.emit()
## The towns that may supply the pending march: town -> its eligibility as
## SupplyLines.eligibility gives it ({} when no pick is under way).
var supply_towns: Dictionary = {}:
	set(v):
		supply_towns = v
		supply_changed.emit()
## The town the preview road starts from.
var supply_town := "":
	set(v):
		supply_town = v
		supply_changed.emit()
## The chosen town's road to the march's end, pack px (empty: none).
var supply_road := PackedVector2Array():
	set(v):
		supply_road = v
		supply_changed.emit()
