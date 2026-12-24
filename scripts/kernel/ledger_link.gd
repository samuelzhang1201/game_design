class_name LedgerLink
extends LedgerEdge
## A line of the LEDGER as the crown believes it: what the chart draws and a
## card tells. One link may stand for many (`count`), where the galaxy folds
## manors into their province.

var id := ""              ## "<type>|<from>|<to>"
var type := ""            ## its row's link_id (data/ledger/ledger_link_types.csv)
var verb := ""
var planned := false      ## not built yet: a ghost, with no account
var planned_note := ""
var governor := ""        ## the character who governs its flow, "" for none
var accounts: Array[LedgerAccount] = []
var count := 1            ## how many links it stands for


## A link of `row`'s type between two nodes.
static func of_row(row: Dictionary, from_id: String, to_id: String) -> LedgerLink:
	var l := LedgerLink.new()
	l.type = String(row["link_id"])
	l.verb = String(row["verb"])
	l.move(from_id, to_id)
	return l


## Puts its ends at `from_id` and `to_id`, and names it by them.
func move(from_id: String, to_id: String) -> void:
	from = from_id
	to = to_id
	id = "%s|%s|%s" % [type, from, to]


## The figure it is drawn by, its first account's: LedgerAccount.IN_WORDS when
## there is none, LedgerAccount.TIE for a tie.
func flow() -> int:
	return LedgerAccount.IN_WORDS if accounts.is_empty() else accounts[0].value


## Whether nothing runs along it: not built, or nobody governs it.
func is_idle() -> bool:
	return planned or vacant


## Counts `other`, folded onto the same two ends, into this one.
func merge(other: LedgerLink) -> void:
	count += 1
	accounts = [accounts[0].plus(other.accounts[0])]


## This link by one of its accounts alone.
func told_by(account: LedgerAccount) -> LedgerLink:
	var l := LedgerLink.new()
	l.from = from
	l.to = to
	l.sentiment = sentiment
	l.vacant = vacant
	l.id = id
	l.type = type
	l.verb = verb
	l.planned = planned
	l.planned_note = planned_note
	l.governor = governor
	l.count = count
	l.accounts = [account]
	return l
