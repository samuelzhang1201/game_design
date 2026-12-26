class_name CrownLoan
extends Obligation
## One loan the crown has not yet repaid: an entry of GameState.loans, in the order of their ids
## (CrownLoans makes, moves and strikes them). A StateRecord (docs/architecture/KERNEL_INTERNALS.md
## §4): read its fields, write it on the record CrownLoan.edit_of hands out. It is owed `to` a
## house of the realm by its family, to CrownLoans.GUILDS, or to a foreign kingdom by its code; one
## that is broken is in default, and a town's revenue pays off what is `left`.

const ALWAYS: Array[String] = ["id", "sum", "repay", "security", "warned", "left"]

var id := 0
## What was lent and what is to be repaid at its term, whole gold.
var sum := 0
var repay := 0
## What the crown pledged for it.
var security: Security = null
## The months before its term the lender last wrote of; 0 before he has.
var warned := 0
var left := 0


func _always() -> Array[String]:
	return super() + ALWAYS


func _new_part(_field: String) -> StateRecord:
	return Security.new()


## An older save names the lender `lender` and marks a default with a flag, `defaulted`.
func read(d: Dictionary) -> void:
	if d.has("lender"):
		d = d.merged({"to": d["lender"], "status": BROKEN if d.get("defaulted", false) else OPEN})
		d.erase("lender")
		d.erase("defaulted")
	super(d)


## The loan with the id, or null.
static func of(state: GameState, p_id: int) -> CrownLoan:
	var at := __index(state, p_id)
	return state.loans[at] if at >= 0 else null


## The loan with the id to write, or null.
static func edit_of(state: GameState, p_id: int) -> CrownLoan:
	var at := __index(state, p_id)
	if at < 0:
		return null
	var loan := StateRecord.edit_at(state.loans, at) as CrownLoan
	loan.touch()
	return loan


## The loan with the id is closed: the crown owes nothing on it any more.
static func strike(state: GameState, p_id: int) -> void:
	var at := __index(state, p_id)
	if at >= 0:
		state.loans.remove_at(at)


static func __index(state: GameState, p_id: int) -> int:
	return state.loans.find_custom(func(loan: CrownLoan) -> bool: return loan.id == p_id)


## What the crown still owes on it, whole gold: its repay, or what is left of it in default.
func owed() -> int:
	return left if is_broken() else repay


## What a loan stands on: a manor of the crown's (`cell`) or a town's revenue (`burg`), its whole
## month of tax. An order names it {manor: cell} or {tariff: burg}.
class Security:
	extends StateRecord
	const MANOR := "manor"
	const TARIFF := "tariff"
	const ALWAYS: Array[String] = ["kind"]
	const SOMETIMES: Array[String] = ["cell", "burg"]
	var kind := ""
	var cell := -1
	var burg := ""

	func _always() -> Array[String]:
		return ALWAYS

	func _sometimes() -> Array[String]:
		return SOMETIMES

	static func of_manor(p_cell: int) -> Security:
		var out := Security.new()
		out.kind = MANOR
		out.cell = p_cell
		return out

	static func of_tariff(p_burg: String) -> Security:
		var out := Security.new()
		out.kind = TARIFF
		out.burg = p_burg
		return out

	## What an order names, or null for anything that is no security.
	static func named(words: Variant) -> Security:
		if not words is Dictionary or (words as Dictionary).size() != 1:
			return null
		var d: Dictionary = words
		if d.has(MANOR) and GameState.is_whole_count(d[MANOR]):
			return of_manor(int(d[MANOR]))
		if d.has(TARIFF) and d[TARIFF] is String:
			return of_tariff(String(d[TARIFF]))
		return null

	## As an order names it.
	func words() -> Dictionary:
		return {MANOR: cell} if kind == MANOR else {TARIFF: burg}

	func same_as(other: Security) -> bool:
		return other != null and kind == other.kind and cell == other.cell and burg == other.burg

	## Between two of a kind: the lower cell or burg code.
	func before(other: Security) -> bool:
		return cell < other.cell if kind == MANOR else burg < other.burg
