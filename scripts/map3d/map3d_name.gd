class_name Map3DName
extends RefCounted
## A name lettered on the map's HUD (Map3DHudLabels), in design px: a kingdom's, or the player's
## capital's. View-only.

var code := ""  ## the kingdom's, or `capital:` and the town's
var text := ""
var pos := Vector2.ZERO  ## the middle of the word
var px := 0.0  ## how tall it is lettered
var cut := 0  ## the size its letters are cut in (MapLettering.cut_px); 0: as tall as it is lettered
var fade := 1.0  ## how much of it shows, 0..1


## The box it is lettered in with `font`.
func box(repo: DataRepository, font: Font) -> Rect2:
	return MapLettering.box_centred(repo, font, text, pos, px, cut)
