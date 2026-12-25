@abstract
class_name PackPlace
extends RefCounted
## What a town, a province and a kingdom of the map pack have in common. Made when the pack is
## loaded (MapPackLoader) and never written after it: what changes in play (who holds a
## province, what a town's treasury has come to) is the state's.

var code := ""
var label := ""
var population := 0
## A town's own point, a province's or a kingdom's centre, in the pack's pixels.
var at := Vector2.ZERO


## The value the world ledger's paths call `field` (WorldLedger, data/realm/world_schema.csv),
## null for one the pack does not give.
@abstract func figure(field: String) -> Variant
