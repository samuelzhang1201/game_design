extends GutTest
## The subjects of the kernel's rules, in their order (docs/architecture/KERNEL_INTERNALS.md §1, #1536):
## a rule names its own subject and those before it, never a later one, so whoever changes a subject
## needs to know only what stands before it. Which file is a rule: test_kernel_layers.gd.
##
## - A new rule's file is put in SUBJECTS, in the subject whose rules it changes; the first subject in
##   which it names nothing later is the lowest it can stand in.
## - LEFT: the pairs that still name a later subject, sorted. It only shrinks: nothing joins it, and a
##   pair that no longer occurs is taken out. A pair goes when what only looks into the state moves to
##   the record it reads, when the call moves up to the caller, or when the caller hands the value in,
##   not through a function that only passes the call on. One that could go only so stays, with a word why.
## - Rules of one subject may name each other.

const SourceCode := preload("res://tests/source_code.gd")
const Layers := preload("res://tests/kernel/test_kernel_layers.gd")

## Lowest first.
const SUBJECTS: Dictionary[String, Array] = {
	# plain values that name no rule of a subject
	"plain": [
		"AzgaarJson", "BattleMapView", "BattleView", "CourtAnswer", "DayReply", "DecisionView", "FactCard",
		"LedgerLink", "LedgerPicture", "LineCard", "ManorBar", "ManorFigure", "MonthYield", "NameForge",
		"OrderQuote", "PrisonerView", "Progress", "TaskCoverage", "TaskView",
	],
	# the map, its manors, weather and works
	"land": [
		"Elevation", "Governance", "Hazards", "IndustrySystem", "ManorBuildings", "ManorEconomy", "ManorFocus",
		"ManorNames", "MapEconomy", "MapIndex", "MapManors", "MapOwnership", "MapTerrain", "RealmBorders",
		"RoadGraph", "WarMarks", "Weather", "WorkshopSystem", "WorldRules",
	],
	# who there is, their ties and minds
	"people": [
		"Belief", "CharacterFactory", "ClaimLedger", "CourtSpeech", "FamilyLosses", "KnowledgeBase",
		"LocationSystem", "OpinionDrift", "RealmFeuds", "RelationshipGraph", "StoryPeople",
	],
	# money, laws, houses, factions, the realms abroad
	"realm": [
		"CrownLoans", "DevelopmentSystem", "FactionSystem", "ForeignCourts", "HouseContract", "LawEffects",
		"LawSystem", "MarketSystem", "Purses", "RealmEconomy", "TownStores", "WorldLedger",
	],
	# units, their men, stores and pay
	"force": [
		"ArmyPay", "ArmyPower", "ArmySeats", "ArmySplit", "ArmyStores", "ArmySystem", "ArmyTerrain", "BattleMatchup",
		"CampSlots", "Desertion", "MilitaryCommanders", "MilitaryPopulation", "MilitaryQuality", "MilitaryRoster",
		"PrisonerBurden", "PrisonerSystem", "Units",
	],
	# the ground, the way and the camps, supply, where the king is
	"march": [
		"ArmyGround", "ArmyRoute", "CampSystem", "Forage", "KingSystem", "MarchClearance", "MarchGround",
		"MarchPath", "MarchRoute", "MarchShore", "MarchWalk", "RoadLoss", "SupplyLines", "SupplyRoad", "WarSheets",
	],
	# the couriers' ride and the letters' store
	"post": [
		"CourierSystem", "MarchLoad", "MissiveLog",
	],
	# what the crown sees and knows
	"sight": [
		"Inquiries", "Intel", "KnownStrength", "ManorBars", "MapTargets", "Sight", "SpySystem",
	],
	# the field, and what a commander makes of a fight
	"battle": [
		"ArmyAttack", "BattleBreak", "BattleCells", "BattleCellsMigration", "BattleCharge", "BattleCommand",
		"BattleContacts", "BattleDeployment", "BattleEngagement", "BattleEnvoys", "BattleEvents", "BattleFormation",
		"BattleLines", "BattleMerge", "BattleOrders", "BattlePairs", "BattleParley", "BattleRanged", "BattleReport",
		"BattleRetreat", "BattleRounds", "BattleRules", "BattleStrength", "BattleSystem", "BattleTacticChoice",
		"BattleTacticUse", "BattleTactics", "BattleTaskSystem", "BattleWayRound", "EnemyAnswer",
	],
	# towns taken and held
	"siege": [
		"DefeatSystem", "SiegeBlockade", "SiegeOpening", "SiegeStorm", "SiegeSystem", "SiegeTactics", "TownMilitia",
	],
	# what a regiment does in its day: marches, tasks, raising, going home
	"regiments": [
		"ArmyConduct", "ArmyGroups", "ArmyMarch", "ArmyTasks", "HouseLevies", "HouseSummons", "HouseWayHome",
		"MilitaryReorganization", "PrisonerCommunications", "PrisonerDisposition", "RecruitmentSystem", "UnitGait",
	],
	# what the enemy wants and does
	"enemy": [
		"BorderWatch", "EnemyAi", "EnemyGarrison", "EnemyHostMarch", "EnemyTargets", "HostSieges", "RaidSystem",
	],
	# the story, the events, the council's own affairs
	"council": [
		"Bond", "ChapterArcs", "ChapterCards", "ConcernScanner", "CouncilDebates", "CouncilSeats", "CourtTies",
		"EventEffects", "EventSystem", "FactionOrders", "OrderCosts", "TriggerDsl", "WarBeats",
	],
	# orders and their checks
	"orders": [
		"ActionSystem", "ActionValidators", "ArmyAbreast", "AuditWriter", "CharacterTools", "SuggestionGenerator",
		"WarDrafts", "WarFront",
	],
	# the letters written for the king
	"letters": [
		"ArmyLetters", "BattleLetters", "BattlePresentation", "InquiryLetter", "MissiveWriter", "MonthLetters",
	],
	# what a page or a card shows
	"pages": [
		"BattleEnvoysView", "CourierCard", "FactionCards", "Ledger", "LedgerCards", "LedgerFlows", "LedgerLinks",
		"LedgerResolvers", "MapCards", "MapObjects", "MapRegiments", "RealmCards", "WarEconomy", "WarFolio",
		"WarGround", "WarPieceSlip", "WarRoom",
	],
	# the day, the month and the campaign
	"month": [
		"CampaignFactory", "Kernel", "MilitaryBootstrap", "OrderPipeline", "TickEngine",
	],
}

const LEFT: Array[String] = [
	"ArmyMarch -> WarDrafts",
	"ArmyPay -> HouseLevies",
	"ArmyPay -> MissiveLog",
	"ArmyPay -> MissiveWriter",
	"ArmyRoute -> ArmyMarch",
	"BattleContacts -> SiegeStorm",
	"BattleContacts -> SiegeSystem",
	"BattlePresentation -> BattleEnvoysView",
	"BattleRetreat -> TownMilitia",
	"BattleStrength -> SiegeSystem",
	"BattleStrength -> SiegeTactics",
	"BattleSystem -> MilitaryReorganization",
	"Bond -> MissiveWriter",
	"BorderWatch -> MissiveWriter",
	"CampSystem -> SiegeSystem",
	"ConcernScanner -> TickEngine",
	"CouncilDebates -> MissiveWriter",
	"CourierSystem -> ArmyMarch",
	"CourierSystem -> ArmyTasks",
	"CourierSystem -> BattleEvents",
	"CourierSystem -> BattleFormation",
	"CourierSystem -> BattleOrders",
	"CourierSystem -> BattleTaskSystem",
	"CourierSystem -> HouseSummons",
	"CourierSystem -> MissiveWriter",
	"CourierSystem -> PrisonerCommunications",
	"CourierSystem -> SpySystem",
	"CourtTies -> MissiveWriter",
	"CrownLoans -> MissiveLog",
	"CrownLoans -> MissiveWriter",
	"DevelopmentSystem -> Units",
	"EnemyAi -> MissiveWriter",
	"EventEffects -> ActionSystem",
	"FactionSystem -> ArmySystem",
	"FactionSystem -> EventEffects",
	"FactionSystem -> HouseLevies",
	"FactionSystem -> MissiveLog",
	"FactionSystem -> MissiveWriter",
	"FactionSystem -> TriggerDsl",
	"FamilyLosses -> BattleOrders",
	"ForeignCourts -> ArmySystem",
	"ForeignCourts -> MissiveLog",
	"ForeignCourts -> MissiveWriter",
	"ForeignCourts -> Units",
	"Hazards -> ArmySystem",
	"Hazards -> Intel",
	"Hazards -> MilitaryRoster",
	"Hazards -> Units",
	"HouseContract -> ArmySystem",
	"HouseContract -> MissiveLog",
	"HouseContract -> Units",
	"HouseLevies -> MissiveWriter",
	"HouseSummons -> MissiveWriter",
	"HouseWayHome -> MissiveWriter",
	"Inquiries -> FactionOrders",
	"Inquiries -> InquiryLetter",
	"KingSystem -> HouseLevies",
	"KnownStrength -> BattlePresentation",
	"LawEffects -> ArmySystem",
	"LawEffects -> Units",
	"LawSystem -> ArmySeats",
	"LawSystem -> BattleRules",
	"LawSystem -> CourierSystem",
	"LawSystem -> MissiveLog",
	"LawSystem -> MissiveWriter",
	"LawSystem -> Units",
	"LedgerResolvers -> TickEngine",
	"ManorBuildings -> RealmEconomy",
	"ManorEconomy -> LawSystem",
	"MapManors -> RealmEconomy",
	"MapManors -> WorldLedger",
	"MarchClearance -> BattleWayRound",
	"MissiveLog -> ActionSystem",
	"MissiveLog -> ArmyLetters",
	"MissiveLog -> Bond",
	"MissiveLog -> CouncilDebates",
	"MissiveLog -> FactionOrders",
	"MissiveLog -> Inquiries",
	"MissiveWriter -> BattleEnvoysView",
	"PrisonerSystem -> BattleRules",
	"RecruitmentSystem -> MissiveWriter",
	"RoadGraph -> MarchPath",
	"Sight -> MissiveWriter",
	"StoryPeople -> TriggerDsl",
	"SupplyLines -> CourierSystem",
	"SupplyLines -> HouseLevies",
	"SupplyLines -> SiegeSystem",
	"TownStores -> SiegeSystem",
	"WorkshopSystem -> TownStores",
	"WorldLedger -> MilitaryPopulation",
]


func test_no_rule_names_a_later_subject() -> void:
	var found := upward()
	var new := found.filter(func(e: String) -> bool: return not e in LEFT)
	assert_eq(new.size(), 0, "a rule names a later subject: move what it asks for down, or the call up (#1536): "
		+ ", ".join(new))
	var gone := LEFT.filter(func(e: String) -> bool: return not e in found)
	assert_eq(gone.size(), 0, "gone, take it out of LEFT: " + ", ".join(gone))


func test_every_rule_stands_in_one_subject() -> void:
	var placed := {}
	for subject: String in SUBJECTS:
		for rule: String in SUBJECTS[subject]:
			assert_false(placed.has(rule), "%s stands in two subjects" % rule)
			placed[rule] = true
	var there := rules().map(SourceCode.shown)
	assert_gt(there.size(), 150, "the scan reads the rules")
	var missing := there.filter(func(name: String) -> bool: return not placed.has(name))
	assert_eq(missing.size(), 0, "put it in a subject: " + ", ".join(missing))
	var unknown := placed.keys().filter(func(name: String) -> bool: return not name in there)
	assert_eq(unknown.size(), 0, "no such rule in the kernel: " + ", ".join(unknown))


func test_the_lists_are_sorted() -> void:
	for list: Array in SUBJECTS.values() + [LEFT]:
		var sorted := list.duplicate()
		sorted.sort()
		assert_eq(list, sorted, "sorted")


## Every pair in which a rule names one of a later subject, "<class> -> <class>", sorted.
static func upward() -> Array:
	var place := {}
	for subject: String in SUBJECTS:
		for rule: String in SUBJECTS[subject]:
			place[rule] = SUBJECTS.keys().find(subject)
	var out: Array = []
	for path: String in rules():
		var name := SourceCode.shown(path)
		for target: String in SourceCode.named_by(path):
			var named := SourceCode.shown(target)
			if place.has(name) and place.has(named) and place[named] > place[name]:
				out.append("%s -> %s" % [name, named])
	out.sort()
	return out


## The scripts of the kernel that are rules.
static func rules() -> Array:
	return Layers.kernel_scripts().filter(func(path: String) -> bool: return Layers.layer_of(path) == Layers.RULES)
