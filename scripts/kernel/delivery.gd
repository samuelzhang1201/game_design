class_name Delivery
extends RefCounted
## What came of an order that reached its unit: what a receipt says of it, and the wagons it set rolling.

const DELIVERED := "delivered"
## A newer order had come first.
const STALE := "stale"
## It could no longer be obeyed.
const LAPSED := "lapsed"
var type := ""
var said: Variant = ""  ## a message; "" or Msg.ok() for nothing
var set_out: Dictionary = {}  ## the day's supply news (SupplyLines.set_out_news); {} for none

func _init(p_type := DELIVERED, p_said: Variant = "") -> void:
	type = p_type
	said = p_said
