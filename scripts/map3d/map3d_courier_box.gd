class_name Map3DCourierBox
extends RefCounted
## Where a courier is drawn on screen (Map3DLayerCouriers.screen_rects): the box
## a click on him hits, design px; whether he is a flat counter (far out, or no
## rider model); the road still ahead of him from where he is drawn (world XZ); and
## whether he has not set out yet.

var rect := Rect2()
var counter := false
var lead: Array[Vector2] = []
var waiting := false
