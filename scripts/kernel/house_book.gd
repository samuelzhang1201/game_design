class_name HouseBook
extends StateRecord
## What stands between the crown and one house of the realm: a row of GameState.houses by its
## family (HouseContract keeps them; the crown's own house has none). A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4): read it with `of`, write it on the one `edit_of`
## hands out. The rules: docs/design/ECONOMY_SYSTEM.md §4, §5.

const ALWAYS: Array[String] = ["purse", "unpaid", "memory", "enemy_days", "log"]
const SOMETIMES: Array[String] = ["summons"]

## The kinds of a line of its log. The line's number is points of regard for MEMORY, else gold.
const MEMORY := "memory"
const DUES := "dues"
const PAY := "pay"
const LOAN := "loan"
const AID := "aid"
## Gold a foreign realm paid it: known to nobody, or found out by the spymaster.
const PLOT := "plot"
const PLOT_FOUND := "plot_found"

## Whole gold: what it has, and the dues it withheld and still owes.
var purse := 0
var unpaid := 0
## What it holds against the crown or for it, -100..100; it fades (fade).
var memory := 0
## The days in a row a foe has stood in its undefended land.
var enemy_days := 0
## Its newest lines, each with its kind (HouseContract.log_line).
var log: Array[Change.Entry] = []
## The king's last call for its men; null before the first.
var summons: Summons = null


func _init(p_purse := 0) -> void:
	purse = p_purse


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Summons.new()


## An older save marks a plot that was found out with a flag, `found`.
func read(d: Dictionary) -> void:
	if (d.get("log", []) as Array).any(func(row: Dictionary) -> bool: return row.has("found")):
		d = d.merged({"log": (d["log"] as Array).map(__of_one_kind)}, true)
	super(d)


## The family's book to read; an empty one for a family that has none.
static func of(state: GameState, family: String) -> HouseBook:
	return state.houses[family] if state.houses.has(family) else HouseBook.new()


## The family's book to write; it has one.
static func edit_of(state: GameState, family: String) -> HouseBook:
	var book: HouseBook = StateRecord.edit(state.houses, family)
	book.touch()
	return book


func remember(points: int) -> void:
	touch()
	memory = clampi(memory + points, -100, 100)


## A month's step of at most `points` toward no memory at all.
func fade(points: int) -> void:
	touch()
	memory -= clampi(memory, -points, points)


static func __of_one_kind(row: Dictionary) -> Dictionary:
	if not row.has("found"):
		return row
	var out := row.merged({"kind": PLOT_FOUND if row["found"] else PLOT}, true)
	out.erase("found")
	return out


## A summons (HouseSummons): when it rode, what the house answered and what came of it.
class Summons:
	extends StateRecord
	const ALWAYS: Array[String] = ["sent_day", "regiments", "answer", "answered_day", "shield_gold", "countered", "sent_early"]

	var sent_day := -1
	## The regiments asked for; none for every one that is free.
	var regiments: Array[String] = []
	## The code of a row of data/realm/summons_answers.csv, and its day; "" and -1 while the courier rides.
	var answer := ""
	var answered_day := -1
	## The gold it paid in place of the men it kept.
	var shield_gold := 0
	## Whether the king has made his one counter-offer.
	var countered := false
	## Whether the house has been thanked for men sent home before their free days ended.
	var sent_early := false


	func _init(p_sent_day := -1, p_regiments: Array = []) -> void:
		sent_day = p_sent_day
		regiments.assign(p_regiments)


	func _always() -> Array[String]:
		return ALWAYS


	func is_answered() -> bool:
		return answer != ""
