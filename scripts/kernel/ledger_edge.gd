@abstract
class_name LedgerEdge
extends RefCounted
## A line of the LEDGER between two nodes: what a reader found (LedgerReading)
## and what the crown believes of it (LedgerLink) have the same two ends.

var from := ""       ## a node id
var to := ""         ## a node id
var sentiment := 0   ## what the one feels for the other; 0 for a line that is no feeling
var vacant := false  ## a governor's tie whose seat is empty


func touches(node_id: String) -> bool:
	return from == node_id or to == node_id


func leaves(node_id: String) -> bool:
	return from == node_id


## The end that is not `node_id`, of a line that touches it.
func other_end(node_id: String) -> String:
	return to if from == node_id else from
