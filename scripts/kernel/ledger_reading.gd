class_name LedgerReading
extends LedgerEdge
## A line as its reader found it (LedgerResolvers.run): the truth, never shown.
## Ledger makes the LedgerLink of it, which holds what the crown was told.

var flow := LedgerAccount.TIE   ## the true figure, LedgerAccount.TIE for a tie
var subject: MapTarget          ## whom Intel is asked about; null: the crown's own books
var key := ""                   ## the fact Intel is asked for
## What each of those who keep a governed flow's books says it is, the governor
## first. Empty for any other flow.
var claims: Array[LedgerAccount] = []


static func between(from_id: String, to_id: String, p_flow: int, p_key: String,
		p_subject: MapTarget = null) -> LedgerReading:
	var r := LedgerReading.new()
	r.from = from_id
	r.to = to_id
	r.flow = p_flow
	r.key = p_key
	r.subject = p_subject
	return r


## A line that is only there or not, with no figure of its own.
static func tie(from_id: String, to_id: String, p_subject: MapTarget = null) -> LedgerReading:
	return between(from_id, to_id, LedgerAccount.TIE, "count", p_subject)


## Between two type spheres: the crown's own total.
static func of_types(from_type: String, to_type: String, p_flow: int, p_key: String) -> LedgerReading:
	return between("type:" + from_type, "type:" + to_type, p_flow, p_key)


func claimed(p_claims: Array[LedgerAccount]) -> LedgerReading:
	claims = p_claims
	return self


func _to_string() -> String:
	return "%s > %s: %d %s of %s, claims %s" % [from, to, flow, key, subject, claims.map(
		func(c: LedgerAccount) -> int: return c.value)]
