@tool
@abstract
class_name Map3DOrderView
extends Control
## A map an order is aimed on: what `ArmyOrderMenu` and `SpyOrderMenu` need
## from either map view, the 3D map (`Map3DView`) or the WAR ROOM
## (`WarRoomView`). Each view extends this and keeps its own drawing.

## A right click on a regiment: its order menu, `at` local design px (the 3D
## map; the WAR ROOM draws its orders instead).
@warning_ignore("unused_signal")
signal army_menu_requested(code: String, at: Vector2)
## A click on the ground: where it landed (pack px) and the screen point.
@warning_ignore("unused_signal")
signal ground_clicked(pack_px: Vector2, screen_px: Vector2)
## A click on a regiment's drawn route.
@warning_ignore("unused_signal")
signal route_clicked(code: String, at: Vector2)
## A drag bent the aimed march's line: its new waypoints, pack px.
@warning_ignore("unused_signal")
signal route_bent(waypoints: PackedVector2Array)
## A right click on the ground: where (pack px) and the screen point.
@warning_ignore("unused_signal")
signal ground_menu_requested(pack_px: Vector2, screen_px: Vector2)

## The order being aimed and the supply point being picked; the menus write it.
var aim := Map3DAim.new()


## Where a pack point is drawn on the view, design px, or null when it is not.
@abstract func screen_pos_of_px(pack_px: Vector2) -> Variant

## The selected regiment, "" none.
@abstract func selected_army() -> String

## The selected regiments.
@abstract func selected_armies() -> Array

## Let the selection go.
@abstract func clear_selection() -> void


## Where the view believes a regiment stands, pack px, or null when the view
## draws it where the kernel has it (the 3D map).
func believed_position(_code: String) -> Variant:
	return null


## The order's confirm has opened: anything the view shows at the pointer goes.
func confirm_opened() -> void:
	pass
