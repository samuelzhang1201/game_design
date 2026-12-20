class_name Map3DLandmarkMark
extends RefCounted
## A high or low point drawn under HEIGHTS (Map3DHudLandmarks.marks): its cell,
## "high" or "low", where it stands, the box a click on it hits and the height
## shown, design px.

var cell := -1
var kind := "high"
var pos := Vector2.ZERO
var rect := Rect2()
var text := ""
