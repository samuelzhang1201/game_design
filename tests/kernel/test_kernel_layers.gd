extends GutTest
## The layers inside the kernel (docs/architecture/KERNEL_INTERNALS.md §1, #1536): names go
## downward only, so whoever changes a rule needs to know only what lies under it.
##
## - TABLES: a class whose row is read from a table (it takes a CsvLine), and TABLES_TOO: their
##   reader, the repository and the plain values that name neither a table nor the state.
## - STATE: a StateRecord, and STATE_TOO: the state itself and what holds, copies and saves it.
## - RULES: every other file. So a new table or record that is in no list shows as soon as one
##   below names it.
## - LEFT: the references upward still to remove, one a pair, sorted. It only shrinks: nothing
##   joins it, and an entry that no longer occurs is taken out. A reference goes when the function
##   moves to where it belongs or the caller hands the value in, not through a function that only
##   passes the call on.

const SourceCode := preload("res://tests/source_code.gd")

enum {TABLES, STATE, RULES}

const TABLES_TOO: Array[String] = [
	"ActionRequest", "Answer", "Calendar", "CsvLine", "DataCsv", "DataLoad", "DataRepository", "DecisionReply",
	"MapGeometry", "MapPackLoader", "Msg", "PackPlace", "StorySource", "WordedRow",
]
const STATE_TOO: Array[String] = [
	"ChangeLog", "Character", "Faction", "GameState", "MilitaryIndex", "Rng", "SaveLoad", "StateCache", "StateRecord",
	"StateTx",
]
const LEFT: Array[String] = [
	"action_signature.gd -> OpinionDrift",
	"ai_doctrine.gd -> SiegeTactics",
	"authored_fact.gd -> KnowledgeBase",
	"authored_person.gd -> CharacterFactory",
	"battle.gd -> FamilyLosses",
	"battle_order.gd -> BattleSystem",
	"battle_record.gd -> BattleReport",
	"battle_record.gd -> FamilyLosses",
	"change.gd -> WorldLedger",
	"change_log.gd -> DevelopmentSystem",
	"change_log.gd -> MapManors",
	"character_trait.gd -> CharacterFactory",
	"character_trait.gd -> DevelopmentSystem",
	"character_trait.gd -> LawEffects",
	"courier.gd -> CourierSystem",
	"courier.gd -> LawSystem",
	"courier_order.gd -> ArmyRoute",
	"courier_order.gd -> HouseSummons",
	"courier_order.gd -> LawSystem",
	"courier_order.gd -> MarchRoute",
	"courier_order.gd -> PrisonerCommunications",
	"crown_loan.gd -> ArmySplit",
	"data_load.gd -> BattleMatchup",
	"data_repository.gd -> ArmySplit",
	"data_repository.gd -> ArmyTerrain",
	"data_repository.gd -> Elevation",
	"data_repository.gd -> EnemyTargets",
	"data_repository.gd -> Forage",
	"data_repository.gd -> LawEffects",
	"data_repository.gd -> ManorEconomy",
	"data_repository.gd -> MapEconomy",
	"data_repository.gd -> MapManors",
	"data_repository.gd -> MarchPath",
	"data_repository.gd -> MarketSystem",
	"data_repository.gd -> RoadGraph",
	"data_repository.gd -> Unit",
	"data_repository.gd -> WarEconomy",
	"data_repository.gd -> WarSheets",
	"data_repository.gd -> Weather",
	"effect.gd -> WorldLedger",
	"event_state.gd -> Bond",
	"game_state.gd -> ArmyGroups",
	"game_state.gd -> CampaignFactory",
	"game_state.gd -> Desertion",
	"game_state.gd -> LocationSystem",
	"king.gd -> MarchRoute",
	"king_report.gd -> FamilyLosses",
	"law_effect.gd -> LawEffects",
	"ledger_order.gd -> OrderCosts",
	"map_pack_loader.gd -> MarketSystem",
	"map_pack_loader.gd -> Unit",
	"military_migration.gd -> ArmySplit",
	"military_migration.gd -> MilitaryBootstrap",
	"missive.gd -> Intel",
	"missive.gd -> MapTarget",
	"missive.gd -> OrderOffer",
	"order_outcome.gd -> EventEffects",
	"siege.gd -> EnemyAi",
	"siege.gd -> SiegeBlockade",
	"siege.gd -> SiegeSystem",
	"siege.gd -> TownMilitia",
	"sighting.gd -> ArmyGround",
	"sighting.gd -> ArmyRoute",
	"sighting.gd -> ArmySystem",
	"sighting.gd -> BattleSystem",
	"sighting.gd -> EnemyAi",
	"sighting.gd -> FactCard",
	"sighting.gd -> Intel",
	"sighting.gd -> MapRegiments",
	"sighting.gd -> MissiveLog",
	"sighting.gd -> MissiveWriter",
	"sighting.gd -> SpySystem",
	"sighting.gd -> TownStores",
	"sighting.gd -> Units",
	"source_trust.gd -> RelationshipGraph",
	"tier_effect.gd -> LawEffects",
	"unit_task.gd -> MarchRoute",
	"war_draft.gd -> ArmyRoute",
	"war_draft.gd -> ArmyStores",
	"war_draft.gd -> MarchRoute",
	"war_draft.gd -> SupplyLines",
	"war_draft.gd -> Units",
	"war_draft.gd -> WarFront",
	"war_plans.gd -> ArmyRoute",
	"war_plans.gd -> MapEconomy",
	"war_plans.gd -> MapManors",
	"war_plans.gd -> MapOwnership",
	"war_plans.gd -> MapTerrain",
	"war_plans.gd -> MarchRoute",
	"war_plans.gd -> WarSheets",
]


func test_no_file_names_a_higher_layer() -> void:
	var found := upward()
	assert_gt(kernel_scripts().size(), 300, "the scan reads the kernel")
	var new := found.filter(func(e: String) -> bool: return not e in LEFT)
	assert_eq(new.size(), 0, "move the function to where it belongs, or let the caller hand the value in (#1536): "
		+ ", ".join(new))
	var gone := LEFT.filter(func(e: String) -> bool: return not e in found)
	assert_eq(gone.size(), 0, "gone, take it out of LEFT: " + ", ".join(gone))


func test_the_lists_are_sorted_and_name_what_is_there() -> void:
	var there := kernel_scripts().map(SourceCode.shown)
	for list: Array in [TABLES_TOO, STATE_TOO, LEFT]:
		var sorted := list.duplicate()
		sorted.sort()
		assert_eq(list, sorted, "sorted")
	for name: String in TABLES_TOO + STATE_TOO:
		assert_has(there, name, "no such class in the kernel")


## What the guard rests on: a row, a record and a rule are each told from their code.
func test_a_file_is_put_in_its_layer() -> void:
	assert_eq(layer_of("res://scripts/kernel/burg.gd"), TABLES, "a row")
	assert_eq(layer_of("res://scripts/kernel/data_repository.gd"), TABLES)
	assert_eq(layer_of("res://scripts/kernel/siege.gd"), STATE, "a record")
	assert_eq(layer_of("res://scripts/kernel/crown_loan.gd"), STATE, "a record two classes down")
	assert_eq(layer_of("res://scripts/kernel/unit.gd"), STATE, "a record that a pack's table fills")
	assert_eq(layer_of("res://scripts/kernel/siege_system.gd"), RULES)


## Every reference upward in the kernel, "<file> -> <class>", sorted.
static func upward() -> Array:
	var out: Array = []
	for path: String in kernel_scripts():
		for named: String in SourceCode.named_by(path):
			if layer_of(named) > layer_of(path):
				out.append("%s -> %s" % [path.get_file(), SourceCode.shown(named)])
	out.sort()
	return out


static func kernel_scripts() -> Array:
	return SourceCode.scripts().filter(func(path: String) -> bool: return path.begins_with("res://scripts/kernel/"))


static func layer_of(path: String) -> int:
	var name := SourceCode.shown(path)
	if name in TABLES_TOO:
		return TABLES
	if name in STATE_TOO or __is_record(load(path)):
		return STATE
	if RegEx.create_from_string("static func \\w+\\(\\w+: CsvLine\\b").search(SourceCode.of(path)) != null:
		return TABLES
	return RULES


static func __is_record(script: Script) -> bool:
	while script != null:
		if script == StateRecord:
			return true
		script = script.get_base_script()
	return false
