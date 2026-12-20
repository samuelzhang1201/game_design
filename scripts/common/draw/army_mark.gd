class_name ArmyMark
extends RefCounted
## A regiment's mark on a map's screen: where it is drawn and the box a click on
## it hits, design px. A counter (ArmyCounter) and the 3D map's far symbol
## (Map3DSymbolMarker) are marks; the picker and the HUD read these three.

## The regiment it names (a stack's top one).
var code := ""
## Its centre, design px.
var pos := Vector2.ZERO
## The box a click on it hits, design px.
var rect := Rect2()
