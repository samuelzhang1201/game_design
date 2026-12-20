class_name ArmyCounter
extends ArmyMark
## The flat counter of a unit with no piece on the map (ArmyCounters.layout):
## a glyph square joined to a box in its realm's hue stating its headcount.

## Its headcount (the box's text unless fogged), and the text drawn.
var size := 0.0
var text := ""
var font_px := 1
## The glyph square and the count box, design px (set once laid out).
var icon := Rect2()
var count := Rect2()
## "fleet", "crown" or "army"; its piece (MapRegiments.army_piece); its realm's hue.
var glyph := "army"
var piece := ""
var color := Color.WHITE
var naval := false
var royal := false
