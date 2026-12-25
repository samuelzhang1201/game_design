class_name MilitaryMigration
extends StateRecord
## How this reign's army came to be people: enlisted as the reign began, or taken over from a save
## of before the ledger of people, and which regiments were divided to keep the living cap.
## GameState.military_migration, null while the army has no people yet (MilitaryBootstrap). A
## StateRecord (docs/architecture/KERNEL_INTERNALS.md §4).

const ALWAYS: Array[String] = ["version", "status", "organization_version", "organization_pending"]
const SOMETIMES: Array[String] = ["event_id", "living_cap_version", "living_unit_mapping",
	"living_cohort_mapping", "living_reason", "recruitment_blocked", "conflicts", "unit_mapping",
	"origin_rule", "origin_estimates", "reconstructed_provenance", "opening_population_fallback",
	"historical_identity_rule", "historical_population_rule",
	"import_main_v7", "import_evidence", "siege_record", "occupation"]

var version := 0  ## MilitaryBootstrap.VERSION once the people are there
var status := ""
var event_id := ""  ## the receipt they were enlisted under
var organization_version := 0  ## 1 once every regiment was divided that had to be
var organization_pending := false  ## some wait to be divided: for the day under way, or a round
var living_cap_version := 0
var living_unit_mapping: Dictionary = {}  ## a divided regiment -> the codes of its parts, itself the first
var living_cohort_mapping: Dictionary = {}  ## the same for its cohorts
var living_reason: Variant = {}
var unit_mapping: Dictionary = {}  ## the parts an older save had divided already
var recruitment_blocked := false  ## more men serve from somewhere than live there
var conflicts: Array = []  ## where: {source, occupied, eligible, reason}
# Where the men of an older save were found to come from.
var origin_rule := ""
var origin_estimates: Array = []  ## a message for each estimate
var reconstructed_provenance: Array = []  ## the regiments whose origin was worked out
var opening_population_fallback: Array = []
var historical_identity_rule := ""
var historical_population_rule := ""
var import_main_v7: OldLedger = null  ## the ledger of a version-7 save, not yet taken over
var import_evidence: OldLedger = null  ## and once it was
var siege_record: Moved = null
var occupation: Moved = null


func _always() -> Array[String]:
	return ALWAYS


func _sometimes() -> Array[String]:
	return SOMETIMES


func _new_part(field: String) -> StateRecord:
	return OldLedger.new() if field.begins_with("import") else Moved.new()


## The notes, to write; made with the first.
static func edit_of(state: GameState) -> MilitaryMigration:
	state.military_migration = state.military_migration.to_write() as MilitaryMigration \
		if state.military_migration != null else MilitaryMigration.new()
	state.military_migration.touch()
	return state.military_migration


## The people are there, as this build keeps them.
static func is_done(state: GameState) -> bool:
	return state.military_migration != null and state.military_migration.version == MilitaryBootstrap.VERSION


static func blocks_recruitment(state: GameState) -> bool:
	return state.military_migration != null and state.military_migration.recruitment_blocked


static func is_pending(state: GameState) -> bool:
	return state.military_migration != null and state.military_migration.organization_pending


## The codes of the parts `unit` was divided into, itself the first; it alone when it was not.
static func parts_of(state: GameState, unit: String) -> Array:
	return state.military_migration.living_unit_mapping.get(unit, [unit]) if state.military_migration != null else [unit]


## What a version-7 save says of its own ledger.
class OldLedger:
	extends StateRecord

	const OF_LEDGER: Array[String] = ["organization_version", "organization_pending", "unit_mapping", "conflicts"]
	const OF_FAULT: Array[String] = ["sideless_battle"]

	var organization_version := -1  ## -1 for a number that is none
	var organization_pending := false
	var unit_mapping: Dictionary = {}
	var conflicts: Array = []
	var sideless_battle := false  ## a battle still fought has no list for one side


	func _always() -> Array[String]:
		return OF_LEDGER


	func _sometimes() -> Array[String]:
		return OF_FAULT


	func read(d: Dictionary) -> void:
		var row := d.duplicate()
		if not ArmySplit.is_whole_count(d.get("organization_version", -1)):
			row["organization_version"] = -1
		super(row)


## Once that figures an older save kept elsewhere were moved to a record of their own (Siege.migrate).
class Moved:
	extends StateRecord

	const OF_MOVE: Array[String] = ["day", "reason"]
	const COUNTS: Array[String] = ["minds", "towns"]

	var day := 0
	var reason: Variant = {}
	var minds := 0  ## the hosts whose siege it was
	var towns := 0  ## the towns they had taken


	func _init(p_day := 0, p_reason: Variant = {}) -> void:
		day = p_day
		reason = p_reason


	func _always() -> Array[String]:
		return OF_MOVE


	func _sometimes() -> Array[String]:
		return COUNTS
