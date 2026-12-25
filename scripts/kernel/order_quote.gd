class_name OrderQuote
extends RefCounted
## What an order the screens offer would cost, and why it cannot be given: a side's order in a battle
## (BattleView.SideOrder) and a unit's task there (TaskView.Quote).

## A message; Msg.ok() for an order that can be given.
var reason: Variant = Msg.ok()
## The courier's fee, 0 for none.
var courier_gold := 0
var filing_gold := 0
## Given where the king stands, with no courier.
var local := false
