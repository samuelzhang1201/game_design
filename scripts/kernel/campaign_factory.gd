class_name CampaignFactory
extends RefCounted
## Builds a new reign's GameState from the data: the opening metrics, the
## council, the army and its personnel, the raid hosts, the town stores, the
## laws, the prologue's scheduled beats. Moved out of GameState (which is now
## the state alone) for the kernel (docs/architecture/ARCHITECTURE_CHANGES.md).

## Why the last new_campaign returned null ("" after a good one): the kernel's
## own reason, not player wording.
static var last_error: Variant = ""   # a message (a diagnostic) or a String not moved yet

## Every metric a campaign starts with, in one place: new_campaign seeds a
## fresh state from it and GameState.from_dict fills whatever an older save is
## missing, so nothing that reads `state.metrics` can meet an absent key.
## Called without a repository (from_dict has none at hand) every figure is
## 0 — the honest default for the pools, and an older save carries the rest.
static func default_metrics(data: DataRepository = null) -> Dictionary:
	var b := func(key: String) -> float: return 0.0 if data == null else data.bal(key)
	return {
		# The CROWN's pools — the realm's treasury and stores 
		# (marked with the crown).
		"treasury": b.call("start_treasury"),
		"strategic": 0.0,
		"grain": 0.0,  # the CIVIL pool (spec 2026-09-14 §5); the key stays for its readers
		# The LORD's own purse — what the player's house holds as lord of its
		# own provinces and may spend freely (marked with
		# the family's arms). Its own manors pay into it; manors inside the
		# realm are bought from it.
		"lord_gold": 0.0,
		"lord_strategic": 0.0,
		"lord_civil": 0.0,
		"tax_rate": b.call("start_tax_rate"),
		"tariff_rate": b.call("start_tariff_rate"),
		"tax_income": 0.0,
		"admin_capacity": b.call("admin_base"),
		"legitimacy": b.call("start_metric_default"),
		"unrest": 0.0,
		"army_quality": b.call("start_metric_default"),
		"church_opinion": b.call("start_metric_default"),
		"peasant_contentment": b.call("start_metric_default"),
		"road_income_bonus": 0.0,
		"grain_ration": 0.0,
	}

## A fresh reign from `seed_value`, or null with last_error set.
static func new_campaign(data: DataRepository, seed_value: int) -> GameState:
	last_error = ""
	var split := ArmySplit.opening_sources(data)
	if split.has("error"):
		last_error = split["error"]
		return null
	var s := GameState.new()
	s.map_id = data.map_id
	s.king_state = KingSystem.initial_state(data)
	s.rng = Rng.new(seed_value)
	s.metrics = default_metrics(data)
	s.characters = CharacterFactory.build_roster(data)
	# One truth: the pack's economy row seeds the
	# player's treasury and rates over the balance defaults above — after the
	# roster, because the chest is the crown's own provinces'
	# and the crown is the player character's house.
	WorldLedger.seed_metrics(data, s)
	HouseContract.ensure(data, s)
	ForeignCourts.ensure(data, s)
	# The validated army as its units (spec 2026-10-07-army-split-and-ground §3).
	s.army_roster = split["roster"]
	s.town_seat = split["seats"]
	var personnel := MilitaryBootstrap.initialize(data, s)
	if personnel.has("error"):
		last_error = personnel["error"]
		return null
	ArmySystem.ensure(data, s)
	HouseLevies.ensure(data, s)
	# The raid hosts stand at their assembly points until their day (spec
	# 2026-10-07-enemy-ai-and-battle §2): foes, not regiments.
	for host: Dictionary in data.raid_hosts:
		EnemyAi.spawn(data, s, host)
	# The pools as each town holds them (spec 2026-10-07-army-supply-lines §3.1).
	TownStores.seed_from_pools(data, s)
	# The laws start as the metrics and the pack's economy row left them.
	LawSystem.seed(data, s)
	DevelopmentSystem.seed(data, s)
	for id in s.characters:
		if s.characters[id].seat != "":
			s.council[s.characters[id].seat] = id
	# The prologue is a chain, not a pool: a chapter beat whose row names a
	# start_tick is scheduled here, so a new reign opens on the first council
	# rather than on whatever the random roll happens to pick
	# (data/story/chapter_events.csv, game_story/chapter_0/chapter_0_events.md).
	for row: Dictionary in data.chapter_events:
		var start := String(row.get("start_tick", "")).strip_edges()
		if start != "":
			s.event_state["scheduled"].append(
				{"event_id": String(row["event_id"]), "due_tick": int(start)})
	s.relationships = RelationshipGraph.init_from_data(data)
	s.knowledge = KnowledgeBase.init_from_data(data, s)
	s.source_trust = SourceTrust.init_from_relationships(data, s)
	# The pack's zones are the reign's opening hazards (spec 2026-10-07-war-room-p2 §2.2).
	Hazards.seed_pack(data, s, 0)
	# The reign opens with its provinces' wealth already settled (Ruling 15).
	Intel.settle_wealth_tiers(data, s)
	return s
