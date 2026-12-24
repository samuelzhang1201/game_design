class_name LedgerLink
extends LedgerLink.Edge
## A line of the LEDGER as the crown believes it: what the chart draws and a
## card tells. One link may stand for many (`count`), where the galaxy folds
## manors into their province.

var id := ""              ## "<type>|<from>|<to>"
var type := ""            ## its row's link_id (data/ledger/ledger_link_types.csv)
var verb := ""
var planned := false      ## not built yet: a ghost, with no account
var planned_note := ""
var governor := ""        ## the character who governs its flow, "" for none
var accounts: Array[Account] = []
var count := 1            ## how many links it stands for


## A line of the LEDGER between two nodes: what a reader found (Reading)
## and what the crown believes of it (LedgerLink) have the same two ends.
@abstract
class Edge:
	extends RefCounted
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


## One account of a LEDGER line's flow: a figure or words, whose they are and
## how old. A line has as many as there are people who tell it differently.
## Made once and not changed afterwards but by `and_by`.
class Account:
	extends RefCounted
	## `value` of a line that is a tie: it has no figure.
	const TIE := -1
	## `value` of a flow the crown has only in words (`text`).
	const IN_WORDS := -2
	## Intel's levels, the best first.
	const LEVELS := ["full", "general", "basic"]

	var value := TIE
	var text: Variant = ""     ## the figure or the words, a String or a message
	var source: Variant = ""   ## who says so, a String or a message
	var day := 0               ## GameState.absolute_day of the telling
	var level := "full"

	func _init(p_value: int, p_text: Variant, p_source: Variant, p_day: int, p_level := "full") -> void:
		value = p_value
		text = p_text
		source = p_source
		day = p_day
		level = p_level

	## A figure somebody of the crown's own gives.
	static func figure(p_value: int, p_source: Variant, p_day: int) -> Account:
		return Account.new(p_value, Intel.num(p_value), p_source, p_day)

	## The same figure told by `other` too.
	func and_by(other: Account) -> void:
		source = Msg.make("ledger.source.both", {"first": source, "next": other.source})

	func is_worse_than(other: Account) -> bool:
		return LEVELS.find(level) > LEVELS.find(other.level)

	## This account and `other`'s as one, for two lines drawn as one: a figure
	## only while both are figures at one level, else words at the worse level
	## (never words added to numbers). The words bring their source with them;
	## between two of one level this one's stays.
	func plus(other: Account) -> Account:
		var words := value == IN_WORDS or other.value == IN_WORDS or level != other.level
		var worse := other if other.is_worse_than(self) else self
		var since := mini(day, other.day)
		if words:
			return Account.new(IN_WORDS, worse.text, worse.source, since, worse.level)
		var sum := TIE if value < 0 and other.value < 0 else maxi(value, 0) + maxi(other.value, 0)
		return Account.new(sum, Intel.num(sum) if sum >= 0 else "", source, since, level)


## A line as its reader found it (LedgerResolvers.run): the truth, never shown.
## Ledger makes the LedgerLink of it, which holds what the crown was told.
class Reading:
	extends Edge
	var flow := Account.TIE   ## the true figure, Account.TIE for a tie
	var subject: MapTarget    ## whom Intel is asked about; null: the crown's own books
	var key := ""             ## the fact Intel is asked for
	## What each of those who keep a governed flow's books says it is, the governor
	## first. Empty for any other flow.
	var claims: Array[Account] = []

	static func between(from_id: String, to_id: String, p_flow: int, p_key: String,
			p_subject: MapTarget = null) -> Reading:
		var r := Reading.new()
		r.from = from_id
		r.to = to_id
		r.flow = p_flow
		r.key = p_key
		r.subject = p_subject
		return r

	## A line that is only there or not, with no figure of its own.
	static func tie(from_id: String, to_id: String, p_subject: MapTarget = null) -> Reading:
		return between(from_id, to_id, Account.TIE, "count", p_subject)

	## Between two type spheres: the crown's own total.
	static func of_types(from_type: String, to_type: String, p_flow: int, p_key: String) -> Reading:
		return between("type:" + from_type, "type:" + to_type, p_flow, p_key)

	func claimed(p_claims: Array[Account]) -> Reading:
		claims = p_claims
		return self

	func _to_string() -> String:
		return "%s > %s: %d %s of %s, claims %s" % [from, to, flow, key, subject, claims.map(
			func(c: Account) -> int: return c.value)]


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


## The figure it is drawn by, its first account's: Account.IN_WORDS when
## there is none, Account.TIE for a tie.
func flow() -> int:
	return Account.IN_WORDS if accounts.is_empty() else accounts[0].value


## Whether nothing runs along it: not built, or nobody governs it.
func is_idle() -> bool:
	return planned or vacant


## Counts `other`, folded onto the same two ends, into this one.
func merge(other: LedgerLink) -> void:
	count += 1
	accounts = [accounts[0].plus(other.accounts[0])]


## This link by one of its accounts alone.
func told_by(account: Account) -> LedgerLink:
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
