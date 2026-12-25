class_name ManorFigure
extends RefCounted
## One number a manor's bar shows (ManorBar): exact when its two ends are the same, else the range
## a report gives.

var lo := 0
var hi := 0


func _init(p_lo: int, p_hi: int) -> void:
	lo = p_lo
	hi = p_hi


func middle() -> int:
	return (lo + hi) >> 1
