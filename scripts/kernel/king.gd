class_name King
extends StateRecord
## Where the king himself is and where he is bound, whom he rides with, and what he has heard of
## his battles: GameState.king_state, which is always there. KingSystem moves him. A StateRecord
## (docs/architecture/KERNEL_INTERNALS.md §4): a writer takes it with edit_of.

const STATIONARY := "stationary"
const TRAVELLING := "travelling"
## On his way to the regiment he will ride with, and with it.
const RENDEZVOUS := "rendezvous"
const FOLLOWING := "following"
## Leaving a battle for a town of his.
const SAFE_DEPARTURE := "safe_departure"

const ALWAYS: Array[String] = ["x_m", "y_m", "route", "follow_code", "travel_state", "last_advanced_day"]
const SOMETIMES: Array[String] = ["reason", "battle_reports", "battle_untold"]
## Keys of older saves that nothing reads.
const __RETIRED: Array[String] = ["last_report", "last_report_dispatched", "safe_battle_id", "safe_destination",
	"safe_origin_m"]

var x_m := -1  ## -1: a save from before the king had a place (KingSystem.ensure gives him one)
var y_m := -1
var route: Array = []  ## the road before him, [x_m, y_m] each
var follow_code := ""
var travel_state := STATIONARY
var last_advanced_day := 0
var reason: Variant = ""  ## why he travels, a message
## The battle reports he has, as they reached him (BattleEvents.receive_report).
var battle_reports: Array[KingReport] = []
## Battle id -> its events since its last letter (BattleLetters).
var battle_untold: Dictionary = {}


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func read(d: Dictionary) -> void:
	super(d)
	for key in __RETIRED:
		extra.erase(key)


static func from_dict(d: Dictionary) -> King:
	var king := King.new()
	king.read(d)
	return king


## The king of `state`, to be written (StateRecord.to_write).
static func edit_of(state: GameState) -> King:
	state.king_state = state.king_state.to_write() as King
	state.king_state.touch()
	return state.king_state


func clone() -> King:
	return super() as King


func is_placed() -> bool:
	return x_m >= 0


func at() -> Vector2i:
	return Vector2i(x_m, y_m)


func road() -> Array:
	return StateRecord.from_pairs(route)


func stand(where: Vector2i) -> void:
	x_m = where.x
	y_m = where.y


## Sets out along `points`, whole metres: how, with whom ("" for alone) and why.
func set_out(points: Array, how: String, with: String, why: Variant) -> void:
	route = StateRecord.to_pairs(points)
	travel_state = how
	follow_code = with
	reason = why


## His journey is over, or he waits for the regiment he rides with (`how`).
func halt(how := STATIONARY) -> void:
	route = []
	travel_state = how
