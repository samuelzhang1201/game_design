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
	# plain values that name no rule of a subject, and the letters' store
	"plain": [
		"AzgaarJson", "BattleMapView", "BattleView", "CourtAnswer", "DayReply", "DecisionView", "Delivery",
		"DevMode", "FactCard", "LedgerLink", "LedgerPicture", "LineCard", "ManorBar", "ManorFigure", "MissiveLog",
		"MonthYield", "NameForge", "OrderQuote", "PrisonerView", "Progress", "TaskCoverage", "TaskView",
	],
	# the map, its manors, weather and works; what a law is
	"land": [
		"Elevation", "Governance", "Hazards", "IndustrySystem", "LawSystem", "ManorBuildings", "ManorEconomy",
		"ManorFocus", "ManorNames", "MapEconomy", "MapIndex", "MapManors", "MapOwnership", "MapTerrain",
		"MarchAbroad", "ProvinceRoads", "RealmBorders", "TownWalls", "WarMarks", "Weather", "WorldFigures", "WorldRules",
	],
	# who there is, their ties and minds
	"people": [
		"Belief", "CharacterFactory", "ClaimLedger", "CourtSpeech", "FamilyLosses", "KnowledgeBase",
		"LocationSystem", "OpinionDrift", "RealmFeuds", "RelationshipGraph", "StoryPeople",
	],
	# money, houses, factions
	"realm": [
		"FactionSystem", "HouseContract", "ManorPrice", "Purses", "RealmEconomy", "WorldLedger",
	],
	# units, their men and stores; the towns' stores and trade, loans, and the realms abroad
	"force": [
		"ArmyPower", "ArmySeats", "ArmySplit", "ArmyStores", "ArmySystem", "ArmyTerrain", "BattleMatchup",
		"CampLaws", "CampSlots", "CrownLoans", "Desertion", "DevelopmentSystem", "ForeignCourts", "GoodsFactor", "HouseMen",
		"LawEffects", "LordGoods", "MarketSystem", "MilitaryCommanders", "MilitaryPopulation", "MilitaryQuality",
		"MilitaryRoster", "PrisonerBurden", "PrisonerSystem", "RealmLetters", "SiegeGround", "TownStores", "Units",
		"WorkshopSystem",
	],
	# the ground, the way and the camps, who defends a town, supply, where the king is
	"march": [
		"ArmyGround", "ArmyRoute", "CampSystem", "Forage", "KingSystem", "MarchClearance", "MarchDay", "MarchGround",
		"MarchPath", "MarchRoute", "MarchShore", "MarchWalk", "RoadGraph", "RoadLoss", "SupplyLines", "SupplyRoad",
		"TownMilitia", "WarSheets",
	],
	# the couriers' ride, a decree's among them
	"post": [
		"CourierNews", "CourierSystem", "LawDecrees",
	],
	# what the crown sees and knows
	"sight": [
		"Intel", "KnownStrength", "ManorBars", "MapTargets", "Sight", "SightLetters", "SpySystem",
	],
	# the field, and what a commander makes of a fight
	"battle": [
		"ArmyAttack", "BattleApproach", "BattleBreak", "BattleCells", "BattleCellsMigration", "BattleCharge", "BattleCommand",
		"BattleContacts", "BattleDeployment", "BattleEngagement", "BattleEnvoys", "BattleEvents", "BattleFormation",
		"BattleKingsRite", "BattleLines", "BattleMerge", "BattleOrders", "BattlePairs", "BattleParley", "BattleRanged", "BattleReport",
		"BattleRetreat", "BattleRounds", "BattleRules", "BattleStrength", "BattleSystem", "BattleTacticChoice",
		"BattleTacticUse", "BattleTactics", "BattleTaskSystem", "BattleWayRound", "EnemyAnswer",
	],
	# towns taken and held
	"siege": [
		"DefeatSystem", "SiegeBlockade", "SiegeOpening", "SiegeOrders", "SiegeStorm", "SiegeSystem", "SiegeTactics",
	],
	# what a regiment does in its day: marches, tasks, raising, pay, going home; the day of the battles
	"regiments": [
		"ArmyConduct", "ArmyGroups", "ArmyMarch", "ArmyPay", "ArmySieges", "ArmyTasks", "BattleDay", "HouseLevies", "HouseSummons",
		"HouseWayHome", "IdleRegiments", "MarchForecast", "MarchLoad", "MilitaryReorganization", "OrderLetters",
		"PrisonerCommunications", "PrisonerDisposition", "RecruitmentSystem", "RegimentLetters", "UnitGait",
	],
	# what the enemy wants and does
	"enemy": [
		"BorderWatch", "EnemyAi", "EnemyGarrison", "EnemyHostMarch", "EnemyMuster", "EnemyRelief", "EnemyTargets", "HostSieges",
		"RaidSystem",
	],
	# the story, the events, the council's own affairs
	"council": [
		"Bond", "ChapterArcs", "ChapterCards", "ConcernScanner", "CouncilDebates", "CouncilLetters", "CouncilPhase", "CouncilSeats",
		"CourtTies", "EventEffects", "EventSystem", "FactionCourse", "FactionOrders", "Inquiries", "InquiryLetter",
		"OrderCosts", "Punishments", "RealmOrders", "RevoltClock", "RevoltHostage", "Revolts", "TriggerDsl", "WarBeats",
	],
	# orders and their checks
	"orders": [
		"ActionSystem", "ActionValidators", "ArmyAbreast", "AuditWriter", "CharacterTools", "CourierArrivals",
		"SuggestionGenerator", "WarDrafts", "WarFront",
	],
	# the letters written for the king
	"letters": [
		"ArmyLetters", "BattleEnvoysView", "BattleLetters", "BattlePresentation", "BattleRiteView", "MissiveBoard", "MissiveWriter",
		"MonthLetters", "SiegeLetters",
	],
	# what a page or a card shows
	"pages": [
		"Chronicle", "CourierCard", "FactionCards", "Ledger", "LedgerCards", "LedgerFlows", "LedgerLinks", "LedgerResolvers",
		"MapCards", "MapObjects", "MapRegiments", "RealmCards", "SiegePage", "WarEconomy", "WarFolio", "WarGround",
		"WarPieceSlip", "WarRoom",
	],
	# the day, the month and the campaign
	"month": [
		"CampaignFactory", "Kernel", "MilitaryBootstrap", "OrderPipeline", "TickEngine",
	],
}

const LEFT: Array[String] = [
	"FactionSystem -> TriggerDsl",
	"MarchClearance -> BattleWayRound",
	"StoryPeople -> TriggerDsl",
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
