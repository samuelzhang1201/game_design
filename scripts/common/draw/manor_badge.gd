class_name ManorBadge
extends RefCounted
## A manor's output badge on a map (ManorBadges): the good it makes and how
## much, at a settlement's place; once placed, the disc, the number chip and
## the box a click on it hits, design px.

## The manor's cell, the settlement it is drawn at, its good and units a month.
var cell := -1
var burg := ""
var good := ""
var units := 0.0
## Where it stands, design px.
var center := Vector2.ZERO
## Set by ManorBadges.place: the number shown, the disc's square, the chip
## (`has_label` false: none), the art or the category glyph, the ring's colour,
## and the whole box.
var text := ""
var badge := Rect2()
var has_label := false
var label := Rect2()
var texture: Texture2D
var glyph := ""
var ring := Color.WHITE
var rect := Rect2()
