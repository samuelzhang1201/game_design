class_name Missive
extends StateRecord
## One letter to the crown, an entry of GameState.missives: what it is about, its title and what it
## says, a fact a line. MissiveWriter and its fellows write letters; MissiveLog files them and is the
## one that changes a filed letter. Whole numbers and strings only.
## A StateRecord (docs/architecture/KERNEL_INTERNALS.md §4): a writer takes one with edit_of.
##
## A title and a fact's label are messages (letter.title.*, letter.label.*), or a data table's label
## as it stands; the screens word them. A fact with no label ("") is a sentence of the
## letter, printed alone (Words.fact_line).

const ALWAYS: Array[String] = ["id", "kind", "column", "day", "title", "facts", "opened"]
const SOMETIMES: Array[String] = ["seen", "bond"]
const FLAT: Array[String] = ["supply", "battle"]
const BY_HAND: Array[String] = ["subject", "orders"]


## One line of a letter, found by its `key`. `told` is what the line says after its label.
@abstract class Fact:
	extends StateRecord

	var key := ""
	var label: Variant = ""

	## A sentence, or a message the screen words.
	@abstract func told() -> Variant

	static func from_dict(row: Dictionary) -> Fact:
		var fact: Fact
		if row.has("claimed"):
			fact = Audited.new()
		elif row.has("exact"):
			fact = Exact.new()
		elif row.has("lo"):
			fact = Span.new()
		else:
			fact = Said.new()
		fact.read(row)
		return fact

	static func of_rows(rows: Array) -> Array[Fact]:
		var out: Array[Fact] = []
		out.assign(rows.map(from_dict))
		return out


## A number the crown knows.
class Exact:
	extends Fact
	const ALWAYS: Array[String] = ["key", "label", "exact"]

	var exact := 0

	func _init(p_key := "", p_label: Variant = "", value := 0) -> void:
		key = p_key
		label = p_label
		exact = value

	func _always() -> Array[String]:
		return ALWAYS

	func told() -> Variant:
		return Intel.num(exact)


## The true figure of a governed flow, beside what its governor claims (AuditWriter).
class Audited:
	extends Exact
	const WITH_CLAIM: Array[String] = ["key", "label", "exact", "claimed"]

	var claimed := 0

	func _init(p_key := "", p_label: Variant = "", truth := 0, his_word := 0) -> void:
		super(p_key, p_label, truth)
		claimed = his_word

	func _always() -> Array[String]:
		return WITH_CLAIM

	## His word is named when the truth is not what he said.
	func told() -> Variant:
		if claimed == exact:
			return super()
		return Msg.make("intel.reported", {"exact": Intel.num(exact), "claimed": Intel.num(claimed)})


## A number known only to lie between two.
class Span:
	extends Fact
	const ALWAYS: Array[String] = ["key", "label", "lo", "hi"]

	var lo := 0
	var hi := 0

	func _init(p_key := "", p_label: Variant = "", low := 0, high := 0) -> void:
		key = p_key
		label = p_label
		lo = low
		hi = high

	func _always() -> Array[String]:
		return ALWAYS

	## With no width it is one number, and a count of nobody is "none", not "≈ 0–0".
	func told() -> Variant:
		if lo != hi:
			return Msg.make("intel.span", {"lo": Intel.num(lo), "hi": Intel.num(hi)})
		return Msg.make("intel.none") if lo == 0 else Msg.make("intel.about", {"figure": Intel.num(lo)})


## A fact in words: a sentence, or a message the screen words.
class Said:
	extends Fact
	const ALWAYS: Array[String] = ["key", "label", "text"]

	var text: Variant = ""

	func _init(p_key := "", p_label: Variant = "", p_text: Variant = "") -> void:
		key = p_key
		label = p_label
		text = p_text

	func _always() -> Array[String]:
		return ALWAYS

	func told() -> Variant:
		return text


## What the page of the king's bond binds (Bond.write): the branches that read it, and the month they do.
class Terms:
	extends StateRecord
	const ALWAYS: Array[String] = ["branches", "due_tick"]

	var branches: Array[String] = []
	var due_tick := 0

	func _always() -> Array[String]:
		return ALWAYS


## What a letter of the Marshal's on supplies, deserters or plunder is about (ArmyLetters.about).
## `gathers` is only read and kept: letters of older saves have it.
class SupplyNews:
	extends StateRecord
	const ALWAYS: Array[String] = ["about"]
	const SOMETIMES: Array[String] = ["gathers"]

	var about: Array[String] = []
	var gathers := false

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES


## The battle a report tells of: its `details` (BattleReport.for_realm, null until it is over) and
## what was settled after it, already only what the crown may know.
class Fought:
	extends StateRecord
	const ALWAYS: Array[String] = ["battle_id", "settlements"]
	const SOMETIMES: Array[String] = ["details"]

	var battle_id := -1
	var details: KingReport.Told = null
	var settlements: Array[KingReport.Settlement] = []

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	func _new_part(field: String) -> StateRecord:
		return KingReport.Told.new() if field == "details" else super._new_part(field)

	## What a report (MissiveWriter.king_report_payload) says of it.
	static func of_report(report: KingReport) -> Fought:
		var fought := Fought.new()
		fought.battle_id = report.battle_id
		if report.details != null:
			fought.details = report.details.clone() as KingReport.Told
		for settlement in report.settlements:
			fought.settlements.append(settlement.clone() as KingReport.Settlement)
		return fought


## A fact, and the letter it was found in.
class Found:
	extends RefCounted

	var letter: Missive
	var fact: Fact

	func _init(p_letter: Missive, p_fact: Fact) -> void:
		letter = p_letter
		fact = p_fact


var id := 0
var kind := ""
var column := ""  ## how far it is to be believed: one of MissiveLog.COLUMNS
var day := 0
var subject: MapTarget  ## what it is about, and where the map shows it; never changed
var title: Variant = ""
var facts: Array[Fact] = []
## The orders it offers, as they were written, saved as `actions`; never changed. A reader who checks
## them takes copies (MissiveLog.orders_of).
var orders: Array[OrderOffer] = []
var opened := false  ## the king has had it on his desk
var seen := false    ## he has seen it in its dialog, not on the board (GameState.missives_seen_id)
var bond: Terms = null         ## a bond's page while the bond stands
var supply: SupplyNews = null  ## a letter on supplies, deserters or plunder
var battle: Fought = null      ## a report of one battle


func _init(p_kind := "", p_column := "", p_day := 0, about: MapTarget = null, p_title: Variant = "",
		said: Array[Fact] = [], offers: Array[OrderOffer] = []) -> void:
	kind = p_kind
	column = p_column
	day = p_day
	subject = about
	title = p_title
	facts = said
	orders = offers


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _flat() -> Array[String]:
	return FLAT


func _by_hand() -> Array[String]:
	return BY_HAND


func _new_part(field: String) -> StateRecord:
	match field:
		"bond":
			return Terms.new()
		"supply":
			return SupplyNews.new()
		"battle":
			return Fought.new()
	return super(field)


static func from_dict(row: Dictionary) -> Missive:
	var m := Missive.new()
	m.read(row)
	return m


## Fills the empty `missives` from a save.
static func load_all(rows: Array, missives: Array[Missive]) -> void:
	missives.assign(rows.map(from_dict))


func to_dict() -> Dictionary:
	var row := super()
	row["subject"] = subject.to_dict()
	if not orders.is_empty():
		row["actions"] = orders.map(func(offer: OrderOffer) -> Dictionary: return offer.to_dict())
	return row


## An older save says `read` for `opened`, and gives an audit its month (`tick`), which its day tells.
func read(row: Dictionary) -> void:
	var plain := row.duplicate()
	for key: String in ["subject", "facts", "actions", "read", "tick"]:
		plain.erase(key)
	super(plain)
	subject = MapTarget.from_dict(row["subject"])
	facts = Fact.of_rows(row["facts"])
	orders.assign(row.get("actions", []).map(OrderOffer.from_dict))
	if row.has("read"):
		opened = row["read"]


func clone() -> Missive:
	var other := super() as Missive
	other.subject = subject
	other.orders = orders.duplicate()
	return other


func fingerprint() -> int:
	return hash([super(), subject.key(), orders.size()])


## The letter `id` of `state`, to be written (StateRecord.edit).
static func edit_of(state: GameState, id_of_it: int) -> Missive:
	var i := state.missives.find_custom(func(m: Missive) -> bool: return m.id == id_of_it)
	var m := StateRecord.edit_at(state.missives, i) as Missive
	m.touch()
	return m


## Its line `key`, or null. Of two with one key the later stands.
func fact(line: String) -> Fact:
	for i in range(facts.size() - 1, -1, -1):
		if facts[i].key == line:
			return facts[i]
	return null
