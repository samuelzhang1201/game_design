class_name Map3DDisplayMode
extends RefCounted
## How the 3D map shows itself: whether the regiments show at all, whether far
## out they are symbols rather than figures, and the ground's theme. (DEV MODE
## is Map3DGameView's: it changes which regiments the map reads, not how.)
## The view sets it from the screens' commands and the camera; the parts that
## draw read it.

## Any of the fields changed.
signal changed

## Whether the military presentation shows: models, symbols and counters.
var military := true:
	set(v):
		if v != military:
			military = v
			changed.emit()
## Far out the regiments are symbols, not figures (Map3DUnits.symbol_mode).
var symbols := false:
	set(v):
		if v != symbols:
			symbols = v
			changed.emit()
## The ground's theme: "", "manors" or "heights".
var theme := "":
	set(v):
		if v != theme:
			theme = v
			changed.emit()


## Whether the HEIGHTS heat is on the ground.
func heat_on() -> bool: return theme == "heights"
