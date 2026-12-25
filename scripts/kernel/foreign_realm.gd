class_name ForeignRealm
extends StateRecord
## How one foreign realm stands toward the crown: a row of GameState.realms by its kingdom
## (ForeignCourts keeps them; the player's realm has none). A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4): read it with `of`, write it on the one `edit_of`
## hands out. The rules: docs/design/ECONOMY_SYSTEM.md §7.

const ALWAYS: Array[String] = ["standing", "band", "host_day", "gifts", "tribute_row", "log"]
const SOMETIMES: Array[String] = ["tribute"]

## -100..100.
var standing := 0
## The stance the screens show: a row of repo.standing_bands, or a treaty (a pack stance that is no
## band), which never changes.
var band := ""
## The day its host was last across the border; -1 for never.
var host_day := -1
## The months the crown sent it a gift in, of the last year.
var gifts: Array[int] = []
## What the crown pays it now; null for nothing.
var tribute: Tribute = null
var tribute_row := PaidRow.new()
## Its newest moves of standing, each with its reason.
var log: Array[Change.Entry] = []


func _init(p_standing := 0, p_band := "") -> void:
	standing = p_standing
	band = p_band


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(_field: String) -> StateRecord:
	return Tribute.new()


## The kingdom's record to read; an empty one for a kingdom that has none.
static func of(state: GameState, kingdom: String) -> ForeignRealm:
	return state.realms[kingdom] if state.realms.has(kingdom) else ForeignRealm.new()


## The kingdom's record to write; it has one.
static func edit_of(state: GameState, kingdom: String) -> ForeignRealm:
	var realm: ForeignRealm = StateRecord.edit(state.realms, kingdom)
	realm.touch()
	return realm


## A tribute the crown has agreed to: whole gold a month, and the months still to pay.
class Tribute:
	extends StateRecord
	const ALWAYS: Array[String] = ["gold", "months_left"]

	var gold := 0
	var months_left := 0


	func _init(p_gold := 0, p_months := 0) -> void:
		gold = p_gold
		months_left = p_months


	func _always() -> Array[String]:
		return ALWAYS


## The months of tribute paid in full in a row, and the tick of the last of them, -1 for never.
## It outlives the tribute's term, until a month passes without a full payment.
class PaidRow:
	extends StateRecord
	const ALWAYS: Array[String] = ["paid", "last_tick"]

	var paid := 0
	var last_tick := -1


	func _init(p_paid := 0, p_last_tick := -1) -> void:
		paid = p_paid
		last_tick = p_last_tick


	func _always() -> Array[String]:
		return ALWAYS
