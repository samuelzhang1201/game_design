@abstract
class_name MenMove
extends StateRecord
## So many men going from one condition to another on a roster (MilitaryRoster.PERSONNEL_STATES):
## wounded, healed, taken, dead, sent home. OfUnit says it of a unit, and the roster finds which
## of its cohorts they come from (MilitaryRoster.transfer_units); OfCohort says it of one cohort
## (MilitaryRoster.transition). A receipt keeps moves as their saved rows (StateRecord.save_list).

var from := ""
var to := ""
var count := 0


class OfUnit:
	extends MenMove
	const ALWAYS: Array[String] = ["unit_code", "from", "to", "count"]

	var unit_code := ""


	func _init(p_unit_code := "", p_from := "", p_to := "", p_count := 0) -> void:
		unit_code = p_unit_code
		from = p_from
		to = p_to
		count = p_count


	func _always() -> Array[String]:
		return ALWAYS


class OfCohort:
	extends MenMove
	const ALWAYS: Array[String] = ["cohort_id", "from", "to", "count"]

	var cohort_id := ""


	func _init(p_cohort_id := "", p_from := "", p_to := "", p_count := 0) -> void:
		cohort_id = p_cohort_id
		from = p_from
		to = p_to
		count = p_count


	func _always() -> Array[String]:
		return ALWAYS


	## The moves a receipt keeps as rows.
	static func of_rows(rows: Array) -> Array[OfCohort]:
		var moves: Array[OfCohort] = []
		StateRecord.load_list(rows, moves)
		return moves


	## Men of another cohort go in place of these.
	func take_from(p_cohort_id: String) -> void:
		touch()
		cohort_id = p_cohort_id


	## They live, wounded.
	func spare() -> void:
		touch()
		to = "wounded"
