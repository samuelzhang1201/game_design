class_name Map3DSymbolMarker
extends ArmyMark
## A far symbol on the 3D map (Map3DUnitSymbols.marker): one regiment's, or a
## stack of several drawn as one with its other cards behind. `code` is its top
## regiment's, `rect` the whole stack's box.

## Every regiment in the stack, the top one first; how many cards are drawn (at most MAX_CARDS).
var codes: Array[String] = []
var cards := 1
## Where the regiments truly stand, design px: a stack nudged off it draws a line back.
var anchor := Vector2.ZERO
## The top regiment's arm and frame ("own", "hostile", "ghost"), whether royal, its realm's ink.
var arm := ""
var frame := ""
var royal := false
var ink := Color.WHITE
## The top card's own box, design px.
var symbol_rect := Rect2()
