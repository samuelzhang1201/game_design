class_name GameState
extends RefCounted

var tick: int = 0
## The day within the tick, 1..Calendar.DAYS_PER_TICK
## (the smallest unit of time is a day; the clock advances it, and the
## thirtieth day's end is the tick). Saved; an old save loads at day 1.
var day: int = 1
var rng: Rng
var metrics: Dictionary = {}
## What moved each purse since the month began: purse -> PurseMonth (Purses).
var purse_month: Dictionary[String, PurseMonth] = {}
var characters: Dictionary = {}
var council: Dictionary = {}
## What people feel for each other (Tie), found and changed through RelationshipGraph.
var relationships: Array[Tie] = []
## Fact code -> the fact and who knows it (KnowledgeBase).
var knowledge: Dictionary[String, KnownFact] = {}
## "speaker>listener" -> how much the one's word is worth to the other.
var source_trust: Dictionary[String, SourceTrust] = {}
## What was said to whom, and what came of it (ClaimLedger).
var claims: Array[Claim] = []
## Character id -> what they remember being told.
var agent_memory: Dictionary[String, AgentMemory] = {}
## A save's chosen identity from the days of character creation
## ({"first_name", "family_name", "house_was"}): the realm and the ruler are
## no longer customised, so a new reign leaves it empty,
## but an old save may carry it and HouseArms / MapManors still read
## house_was, the royal house's name before it was renamed.
var player_setup: Dictionary = {}
## The king's physical position and current journey. This is separate from
## the royal regiment's piece and the prose location.
var king_state := King.new()
## Where the player stands (data/story/locations.csv). Moving within a region is
## free (LocationSystem); saved with everything else.
var current_location: String = Location.DEFAULT
var cooldowns: Dictionary = {}
var recent_outcomes: Array[OrderOutcome] = []
var promises: Array[RoyalPromise] = []
var event_state := EventState.new()
var pending_event: PendingEvent = null
## Two ministers fallen out over what the king did, until he rules (CouncilDebates); null for none.
var debate: CouncilDebate = null
## The one person the Spymaster is looking into (Inquiries); null for nobody.
var inquiry: Inquiry = null
## The last month closed (TickReport), null before one has; and who has been heard on its
## matters: the ministers one by one, or with `heard_all` the whole council.
var month_report: TickReport = null
var heard_ids: Array[String] = []
var heard_all := false

const SEASONS := ["spring", "summer", "autumn", "winter"]


## The day counted from the reign's first: what works in progress are
## measured against.
func absolute_day() -> int:
	return Calendar.absolute_day(tick, day)

func season() -> String:
	# Calendar is the one place for season and year boundaries.
	return Calendar.season_name(tick).to_lower()

func year() -> int:
	return Calendar.year_of(tick)

## Godot 4.7.1 has a verified engine bug: JSON.parse_string(JSON.stringify(x,
## "", true, true)) mis-decodes a meaningful fraction of float64 values by
## exactly 1 ULP (independently confirmed: ~30% of a 10k-sample random-double
## corpus round-tripped to a different bit pattern). JSON's own float
## formatting/parsing cannot be trusted for save determinism, so every
## numeric leaf is instead round-tripped as a hex-encoded byte string
## (mirrors how Rng.to_dict already string-encodes its state "to preserve
## precision"), which IS bit-exact (0/10000 mismatches on the same corpus).
const _ENCODED_FLOAT_LEN := 17 # "f" + 16 hex nibbles of a float64

static func float_to_hex(v: float) -> String:
	return PackedFloat64Array([v]).to_byte_array().hex_encode()

static func hex_to_float(s: String) -> float:
	return s.hex_decode().decode_double(0)

## True iff s is "i" followed by the canonical rendering of a 64-bit int —
## the shape encode_values gives ints. The check is a str() round trip, so
## it rejects "i007", "i+5", "i1e3" and any game content string that merely
## starts with an i: only what the encoder wrote ever decodes back.
static func _is_encoded_int(s: String) -> bool:
	if s.length() < 2 or s.unicode_at(0) != 105: # 'i'
		return false
	var body := s.substr(1)
	return body.is_valid_int() and str(body.to_int()) == body

## True iff s is exactly "f" followed by 16 lowercase hex digits — the shape
## produced by encode_values below. Strict on purpose: game content strings
## (event ids, reasons, trait names) never accidentally match this 17-char
## shape, but the decoder checks anyway rather than assuming.
static func is_encoded_float(s: String) -> bool:
	if s.length() != _ENCODED_FLOAT_LEN or s.unicode_at(0) != 102: # 'f'
		return false
	for i in range(1, _ENCODED_FLOAT_LEN):
		var c := s.unicode_at(i)
		var is_digit := c >= 48 and c <= 57 # '0'-'9'
		var is_lower_hex := c >= 97 and c <= 102 # 'a'-'f'
		if not (is_digit or is_lower_hex):
			return false
	return true

## Recursively encodes every int/float leaf in an arbitrarily-nested
## Dictionary/Array/scalar, so no float is left to JSON's own number
## text, which can be off in the last bit. Strings pass through unchanged.
##
## Ints and floats encode differently on purpose: JSON.parse
## hands back EVERY number as a float — verified 4.7.2, and ints above 2^53
## come back rounded — so an int written as a bare number would load as a
## float. Attributes, skills and
## ideology are ints, and a loaded campaign must agree in type with a fresh one.
static func encode_values(value):
	if value is Dictionary:
		var out := {}
		for k in value:
			out[k] = encode_values(value[k])
		return out
	elif value is Array:
		var out := []
		for v in value:
			out.append(encode_values(v))
		return out
	elif typeof(value) == TYPE_INT:
		return "i" + str(value)
	elif typeof(value) == TYPE_FLOAT:
		return "f" + float_to_hex(value)
	return value

## A save written before skims were kept per flow holds one whole number
## per man: no one can say which flow it came from, so it is kept under
## "unknown" — his, but no audit of a flow will find it.
static func _migrate_skims(raw: Dictionary) -> Dictionary:
	var out := {}
	for gid in raw:
		var v: Variant = raw[gid]
		if v is Dictionary:
			out[gid] = v
		elif int(v) > 0:
			out[gid] = {"unknown": int(v)}
	return out

static func factions_to_dict(from: Dictionary[String, Faction]) -> Dictionary:
	var out := {}
	for faction: String in from:
		out[faction] = from[faction].to_dict()
	return out


static func factions_from_dict(d: Dictionary) -> Dictionary[String, Faction]:
	var out: Dictionary[String, Faction] = {}
	for faction: Variant in d:
		out[String(faction)] = Faction.from_dict(d[faction])
	return out


## A plain JSON value with every number made whole again (JSON reads them as
## floats); strings untouched.
static func whole(value):
	if value is Dictionary:
		var out := {}
		for k in value:
			out[k] = whole(value[k])
		return out
	elif value is Array:
		var out := []
		for v in value:
			out.append(whole(v))
		return out
	elif typeof(value) == TYPE_FLOAT:
		return int(round(value))
	return value


## The largest number is_whole_count takes: a float above it does not fit an int.
const __MAX_WHOLE_FLOAT := 9.0e18


## Whether a value is a whole number of 0 or more, at most __MAX_WHOLE_FLOAT: an
## int, a finite float with no fraction, or the String of an int. The kernel's
## one check of a whole count, an order's gold and months included (a typed
## 10.5 is refused, never cut to 10).
static func is_whole_count(value: Variant) -> bool:
	if value is String:
		if not value.is_valid_int():
			return false
		return int(value) >= 0
	if not (value is int or value is float):
		return false
	return is_finite(float(value)) and float(value) >= 0 and float(value) <= __MAX_WHOLE_FLOAT \
		and float(value) == floor(float(value))


## Inverse of encode_values: recursively decodes hex-encoded floats back to
## float and encoded ints back to int, leaving everything else (plain
## strings, bools, already-nested structures) untouched.
static func decode_values(value):
	if value is Dictionary:
		var out := {}
		for k in value:
			out[k] = decode_values(value[k])
		return out
	elif value is Array:
		var out := []
		for v in value:
			out.append(decode_values(v))
		return out
	elif value is String and is_encoded_float(value):
		return hex_to_float(value.substr(1))
	elif value is String and _is_encoded_int(value):
		return value.substr(1).to_int()
	return value

## The map pack this campaign is played on (data/world/maps.csv). Part of the
## world definition, so it is saved: reloading must restore the same world,
## not whichever map happens to be default.
var map_id: String = ""
## province_code -> kingdom_code, holding ONLY the provinces that have changed
## hands. An absent province still belongs to whoever the pack says, so an
## untouched campaign carries nothing here and a pack swap re-reads starting
## ownership. Read it through MapOwnership, never directly.
var province_owner: Dictionary = {}
## One line per transfer, about the province: whose it was and whose it became. Same rule as
## opinion deltas — a border that moved must be able to say why.
var territory_log: Array[Change.Entry] = []
## The world ledger's overrides: resolved path -> value, holding ONLY fields
## that have moved (WorldLedger). An absent path still
## reads the pack's starting value. Read and write it through WorldLedger,
## never directly.
var world: Dictionary = {}
## One line per ledger write, about the path; `to` where the field holds a word.
var world_log: Array[Change.Entry] = []
## Manors (MANOR_SYSTEM.md): cell id (as a String, for JSON) -> the family
## holding it, ONLY for manors that changed hands — an absent manor still
## belongs to its province's house. Read through MapManors, never directly.
var manor_owner: Dictionary = {}
## cell id (String) -> [building codes] raised on it (data/economy/manor_buildings.csv).
var manor_buildings: Dictionary = {}
## province code -> the tick its road was built, for the provinces that have one (ProvinceRoads). It
## stays with the province when that changes hands.
var province_road: Dictionary[String, int] = {}
## The buildings going up (building takes time): ManorBuildings.advance_works moves a finished
## one into manor_buildings.
var manor_works: Array[ManorWork] = []
## cell id (String) -> {focus, since}: the chief good a manor was SET to
## work at (data/economy/manor_focus.csv) and the tick it was set, ONLY for manors
## whose focus was chosen — an absent manor works its terrain's default.
var manor_focus: Dictionary = {}
## cell id (String) -> permille (0 or 500) for each war workshop set away
## from full; full is not stored.
var workshop_rate: Dictionary = {}
## cell id (String) -> [building codes] idle THIS month for want of
## inputs: a building whose inputs the lord's stores could not pay for
## makes and eats nothing. Rewritten whole by every settlement
## (IndustrySystem.settle_month).
var idle_buildings: Dictionary = {}
## Kingdom codes whose trade route the crown has closed: a
## closed route still carries its trade in the books, and pays no toll.
var closed_routes: Array = []
## Pool of goods (strategic, civil) -> the gold's worth of it the crown has sold and the factor has not
## yet sold on: what his price falls by (GoodsFactor). A pool of which nothing lies with him is absent.
var factor_stock: Dictionary[String, int] = {}
## flow type -> character id, only flows given away from their seat.
var governors: Dictionary = {}
## character id -> {flow type -> whole gold skimmed on that flow since an
## audit of it last caught him} (the truth). Per FLOW: the audit of a flow
## reads that flow's books, whoever kept them.
var skims: Dictionary[String, Dictionary] = {}
## Every time an audit caught a man skimming; their order says something for one man alone.
var caught: Array[CaughtSkim] = []
## character id -> [record lines], permanent, each a reason (the debrief's data).
var records: Dictionary = {}
## cell id (String) -> province_code, ONLY for manors moved out of their pack
## province: a manor bought across the border joins the realm's province it
## borders. Read through MapManors.province_of, never directly.
var manor_province: Dictionary = {}
## One line per transfer, building, work or focus, about the cell; its `kind` is one of MapManors'
## (OWNER, BUILT, …): a manor that changed must say why.
var manor_log: Array[Change.Entry] = []
## What stands between the crown and each house of the player's realm, by family (HouseContract); the
## crown's house has none.
var houses: Dictionary[String, HouseBook] = {}
## How each foreign realm stands toward the crown, by kingdom (ForeignCourts); the player's has none.
var realms: Dictionary[String, ForeignRealm] = {}
## The crown's open loans (CrownLoans), by id order; loan_next_id is the id the next one takes.
var loans: Array[CrownLoan] = []
var loan_next_id: int = 0
## The custom occasions the crown has asked the houses for an aid on this
## reign (HouseContract.ask_aid), once each.
var aids_asked: Array[String] = []

## The months (ticks) in which the crown has asked for an aid outside custom, oldest first
## (HouseContract.aid_price).
var aids_outside: Array[int] = []
## The factions founded this reign: faction_id -> Faction, written by FactionSystem;
## saved as each one's to_dict().
var factions: Dictionary[String, Faction] = {}
## The faction in arms against the crown, or how its war ended (Revolts); null while there has been none.
var revolt: Revolt = null
## The chapter's stories (ChapterArcs): arc_id -> ChapterArc. A story none of whose
## endings has begun to hold has no record.
var arcs: Dictionary[String, ChapterArc] = {}
## The player's regiments (ArmySystem): code ->
## {morale, wounded, dead, supplies, training, carry_days, the march fields
## x_m / y_m / dest_x_m / dest_y_m / order, the battle stance (a
## battle_stances.csv key) with a delivered stance_next / stance_order_id, and
## disengaging while it falls back from a battle, let_go (the
## other side's units) while it marches on, still near them, from a battle
## that ended quiet, with let_go_until (the last absolute day it enters no battle)
## when it fled, a draw sent it off or a parley's terms spare it, follow_foe (the foe it marches after, ArmyAttack), disengaged_until (the last absolute day of a
## pause with no contact), charge {ready_day}, and the
## house fields of HouseLevies: house, free_days, service {from_day, warned}, going_home,
## cut_off (the day an enemy shut its way home, HouseWayHome), crown_raised, and ArmyPay's pay_days {crown_home, crown_field, house_home,
## house_field}, owed and owed_months}, whole numbers but the stance, order
## and house names. Only the
## player's realm's regiments; the pack's arms stay the headcount.
var regiments: Dictionary[String, Regiment] = {}
## The raider realm's regiments in the field: regiment code -> a state of the
## same shape as `regiments`, kept APART so the player-only iterations (supply
## lines, the LEDGER, hazards, the map) never see a foe. Units.record_or_start
## reads both.
var foes: Dictionary[String, Regiment] = {}
## The enemy hosts' minds (EnemyAi), each from its host's camp_day: host code -> {mode, target_kind,
## target_id, think_day, plunder, siege_id (the record in `sieges` it is in),
## kept_home (why it stayed home on its appear_day: "tribute" / "road_closed",
## ForeignCourts.keeps_home), returns (how often it came home to set out again, EnemyMuster), and what the war beats read of it (WarBeats)},
## ints, strings and an array of ids.
var ai_hosts: Dictionary[String, HostMind] = {}
## One record per besieged town: id "s<n>" -> its Siege.
var sieges: Dictionary[String, Siege] = {}
var siege_next_id := 0
## One per occupied town (SiegeSystem: a capture), either side's: town -> its Occupation.
var occupations: Dictionary[String, Occupation] = {}
## Each company for hire the crown ever paid for, by its code: its last service (Companies).
var companies: Dictionary[String, CompanyService] = {}
## The towns the crown has paid to wall, and only they: town -> its TownWall, in building or standing (TownWalls).
var town_walls: Dictionary[String, TownWall] = {}
## The battles being fought (BattleSystem).
var battles: Array[Battle] = []
## A merged-away battle's id (as a string) -> the id it merged into (BattleMerge);
## Battle.by_id and canonical follow it, chains included.
var battle_aliases: Dictionary = {}
## The warrants of battle by their request's id, kept with what came of them after their battle is over (BattleOrders).
var battle_orders: Dictionary[String, BattleOrder] = {}
## What each regiment and foe was told to do in its battles, by its code (BattleTaskSystem).
var unit_tasks: Dictionary[String, UnitTasks] = {}
## The area tasks by id (ArmyTasks).
var army_tasks: Dictionary[String, ArmyTask] = {}
var army_task_next_id := 0
## Saved daily offers (including no-event), decisions and durable report receipts.
var battle_events: Dictionary[String, BattleEvent] = {}
## The towns lost to a siege (DefeatSystem), one TownTake.Loss per loss.
var town_losses: Array[TownTake.Loss] = []
## The towns the crown took (SiegeSystem.occupation_gains), one TownTake per occupation.
var town_takes: Array[TownTake] = []
## What the crown last knew of the enemy's men (Sighting): key (a foe unit's
## code, or Sighting.HOST_KEY + a host code for the border rumour) -> {kind
## ("unit" | "host"), code, x_m, y_m (whole metres), day (absolute), source
## ("seen" | "spy" | "rumour"), men (an estimate, 0 unknown)}. Ints and
## strings.
var sightings: Dictionary[String, Sighting] = {}
## A foe unit's code -> when it was last touched and last in the scouts' sight (Sight.scout_day).
## An old save has none.
var scout_log: Dictionary[String, ScoutedOn] = {}
## The last id handed to a foe or a battle (a higher id is a newer one).
var foe_next_id := 0
## Every kingdom's army as UNITS: unit code -> its Unit. Split from the pack once, as the
## campaign starts (ArmySplit); read through Units.row / ArmySystem.roster, never directly.
var army_roster: Dictionary[String, Unit] = {}
## One personnel ledger: projects and prisoner batches reference these cohorts.
## unit code -> UnitRoster; saved as each roster's to_dict().
var military_rosters: Dictionary[String, UnitRoster] = {}
## id -> MilitaryCohort; saved as each cohort's to_dict().
var military_cohorts: Dictionary[String, MilitaryCohort] = {}
## Event id -> its receipt, so that no change of the men is made twice.
var military_events: Dictionary[String, PersonnelReceipt] = {}
var prisoner_batches: Dictionary[String, PrisonerBatch] = {}
var prisoner_events: Dictionary[String, CustodyEvent] = {}
var prisoner_proposals: Dictionary[String, PrisonerProposal] = {}
## Whole gold earned by the actual capturing unit, separate from crown funds.
var unit_prize_gold: Dictionary = {}
## What each battle that is over came to, by its id as a string (BattleReport).
var battle_records: Dictionary[String, BattleRecord] = {}
var recruitment_projects: Dictionary[String, RecruitmentProject] = {}
var military_migration: MilitaryMigration = null  ## null while the army has no people yet
## town code -> the one unit holding its seat (ArmyGround).
var town_seat: Dictionary = {}
## The crown's armies as SELECTION GROUPS
## (ArmyGroups), by id; every change with its reason in army_group_log. No rule reads them.
var army_groups: Dictionary[String, ArmyGroup] = {}
var army_group_next_id := 0
var army_group_log: Array[Change.Entry] = []
## The couriers on the road (CourierSystem), walked in ascending id order.
var couriers: Array[Courier] = []
## The last courier id handed out; a higher id is a NEWER order.
var next_courier_id := 0
## The WAR ROOM's pencilled orders
## (WarDrafts): regiment code -> {order, dest_x_m, dest_y_m, tick, day, refused}.
var war_drafts: Dictionary[String, WarDraft] = {}
## The WAR ROOM's plans (WarPlans): the player's own paper — supposed enemy
## pieces and the staff's strokes, in whole metres; no kernel rule reads
## them.
var war_plans := WarPlans.new()
## The letters the crown has received (MissiveLog): an Array
## of Dictionaries, whole numbers and strings only.
var missives: Array[Missive] = []
var next_missive_id := 0
## The highest missive id the player has SEEN (the MISSIVE
## tab counts only letters not yet seen): the board shown marks every letter
## seen; a letter above it is new unless its own `seen` is set (a spy's report
## opened in its dialog). MissiveLog.unseen reads it.
var missives_seen_id := 0
## Each province's wealth tier, 0 poor / 1 middling / 2 rich: settled by
## TickEngine right after the month's economy (Intel.settle_wealth_tiers),
## so a card opened mid-month can never decide what a spy's saved report
## says. province_code -> int.
var wealth_tiers: Dictionary = {}
## Each realm town's strategic stores in SUPPLY UNITS (TownStores), by burg.
## crown and lord sum to metrics.strategic /
## lord_strategic; house is a house's stock the crown may buy.
var town_stock: Dictionary[String, TownStock] = {}
## The supply lines (SupplyLines): regiment code -> its line.
var supply_lines: Dictionary[String, SupplyLine] = {}
## The hazards that come and go (Hazards), by id; an ended one stays (end <= tick).
var hazards: Dictionary[String, Hazard] = {}
## True once the pack's zones were seeded (a new reign, or once for an old save).
var hazards_seeded := false
## Bumped by every change to `hazards` (Hazards' cell index); not saved.
var hazards_rev := 0
## The contacts the last scan refused (BattleContacts.detect): "crown unit|foe" -> what the
## refusal read, so it is not drawn up again until that changes. A cache; not saved.
var contact_refused: Dictionary = {}
## MilitaryIndex's person -> cohort ids, derived from military_cohorts. A cache; not saved.
var military_index: Dictionary = {}
## What the kernel derives from this state and keeps (StateCache): not saved,
## empty in a copy, shared with a transaction's `work` (StateTx.begin).
var cache := StateCache.new()
## How many transactions were committed here (StateTx.commit): not saved.
var commits := 0
## The laws (LawSystem). law_code -> what the crown has decreed.
var law_decree: Dictionary[String, LawDecree] = {}
## The development axes
## (DevelopmentSystem): realm code -> {renaissance, chivalry, tier_renaissance,
## tier_chivalry}, whole numbers; and every move with its reason.
var development: Dictionary = {}
var development_log: Array[Change.Entry] = []
## scope_key ("province:<code>", "town:<code>", "unit:<code>") -> what the place or unit follows.
## One with no entry follows the law's default. Read it through LawSystem.value.
var law_in_force: Dictionary[String, LawsHeld] = {}
## law_code -> the tick until which the law is on cooldown.
var law_cooldown: Dictionary = {}
## The orders the council proposed (SuggestionGenerator.order_key) -> the tick it last did.
var advice: Dictionary = {}
## The phase of the council's help the king keeps whatever the month is (CouncilPhase), "" when it
## follows the months.
var council_phase_kept := ""
## Foraging and desertion. Whole
## numbers and plain Strings only. province code -> per mille of its stores
## stripped by foragers (non-zero entries only).
var forage_stripped: Dictionary = {}
## kingdom code -> grievance points the crown's foraging has stored there.
var grievance: Dictionary = {}
## conduct news key -> the month index it was last told (once-only marks).
var conduct_marks: Dictionary = {}

## The day under way, null between days.
var day_resolution: DayResolution = null
## The clock speed the player last chose (1, 2 or 4; 0 none yet), saved so a
## loaded reign's Space resumes at it. The session writes it on save and reads it on
## load; the kernel never reads it.
var resume_speed := 0

## Bump when the save shape changes incompatibly; from_dict refuses saves
## newer than it knows (write the matching migration when bumping).
## 8: a mobilization's receipt in military_events keeps its request's digest,
## not the request; PersonnelReceipt.read takes the older ones.
## 9: an opinion or attribute log entry's reason is a message;
## from_dict wraps an older save's sentences as Msg.legacy (Character.wrap_old_reasons).
## 10: a territory_log or manor_log entry's reason is a message;
## from_dict wraps an older save's as Msg.legacy (ChangeLog.keep_sentences).
## 11: a world_log entry's reason is a message; from_dict wraps
## an older save's as Msg.legacy (ChangeLog.keep_sentences).
## 12: an army_group_log or development_log entry's reason, and a records line,
## is a message; from_dict wraps an older save's as Msg.legacy.
## 13: whom the crown holds is a mark on the person (Character.HELD); from_dict sets
## it from the story's four flags of an older save (HELD_BY_FLAG).
const SAVE_VERSION := 13
## The oldest save this build loads: a save from before the split names
## regiments that no longer exist.
const MIN_SAVE_VERSION := 6
## The flag by which the story said, before version 13, that somebody was held -> whom.
const HELD_BY_FLAG := {"c0_cassian_held": "char_prophet_cassian", "chancellor_held": "char_chancellor",
	"tomas_held": "char_duke_tomas", "aymer_held": "char_aymer"}
## Provenance for explicit candidate validation, with no production activation.
var loaded_save_version: int = SAVE_VERSION

func to_dict() -> Dictionary:
	var chars := {}
	for id in characters:
		chars[id] = characters[id].to_dict()
	var saved := {
		"version": SAVE_VERSION, "map_id": map_id,
		"tick": encode_values(tick), "day": encode_values(day), "rng": rng.to_dict(),
		"metrics": encode_values(metrics.duplicate()),
		"purse_month": encode_values(StateRecord.save_table(purse_month)),
		"characters": chars, "council": council.duplicate(),
		"relationships": encode_values(StateRecord.save_list(relationships)),
		"knowledge": encode_values(StateRecord.save_table(knowledge)),
		"source_trust": encode_values(StateRecord.save_table(source_trust)),
		"claims": encode_values(StateRecord.save_list(claims)),
		"agent_memory": encode_values(AgentMemory.save_all(agent_memory)),
		"player_setup": player_setup.duplicate(true),
		"king_state": encode_values(king_state.to_dict()),
		"current_location": current_location,
		"cooldowns": encode_values(cooldowns.duplicate()),
		"recent_outcomes": encode_values(StateRecord.save_list(recent_outcomes)),
		"promises": encode_values(StateRecord.save_list(promises)),
		"event_state": encode_values(event_state.to_dict()),
		"pending_event": encode_values(pending_event.to_dict()) if pending_event != null else {},
		"debate": encode_values(debate.to_dict()) if debate != null else {},
		"inquiry": encode_values(inquiry.to_dict()) if inquiry != null else {},
		"month_report": encode_values(month_report.to_dict()) if month_report != null else {},
		"heard_ids": heard_ids.duplicate(),
		"heard_all": heard_all,
		"province_owner": province_owner.duplicate(),
		"territory_log": encode_values(StateRecord.save_list(territory_log)),
		"world": encode_values(world.duplicate()),
		"world_log": encode_values(StateRecord.save_list(world_log)),
		"manor_owner": manor_owner.duplicate(),
		"manor_province": manor_province.duplicate(),
		"manor_buildings": manor_buildings.duplicate(true),
		"province_road": province_road.duplicate(),
		"manor_focus": manor_focus.duplicate(true),
		"workshop_rate": encode_values(workshop_rate.duplicate(true)),
		"idle_buildings": idle_buildings.duplicate(true),
		"closed_routes": closed_routes.duplicate(),
		"factor_stock": encode_values(factor_stock.duplicate()),
		"governors": governors.duplicate(true),
		"skims": encode_values(skims.duplicate(true)),
		"caught": encode_values(CaughtSkim.save(caught)),
		"records": encode_values(records.duplicate(true)),
		"manor_works": encode_values(ManorWork.save(manor_works)),
		"manor_log": encode_values(StateRecord.save_list(manor_log)),
		"houses": encode_values(StateRecord.save_table(houses)),
		"realms": encode_values(StateRecord.save_table(realms)),
		"loans": encode_values(StateRecord.save_list(loans)),
		"loan_next_id": loan_next_id,
		"aids_asked": aids_asked.duplicate(),
		"aids_outside": aids_outside.duplicate(),
		"factions": factions_to_dict(factions),
		"arcs": StateRecord.save_table(arcs),
		"regiments": encode_values(StateRecord.save_table(regiments)),
		"foes": encode_values(StateRecord.save_table(foes)),
		"ai_hosts": encode_values(StateRecord.save_table(ai_hosts)),
		"sieges": encode_values(StateRecord.save_table(sieges)),
		"siege_next_id": siege_next_id,
		"occupations": encode_values(StateRecord.save_table(occupations)),
		"companies": StateRecord.save_table(companies),
		"town_walls": encode_values(StateRecord.save_table(town_walls)),
		"battles": encode_values(StateRecord.save_list(battles)),
		"battle_aliases": battle_aliases.duplicate(true),
		"battle_orders": StateRecord.save_table(battle_orders),
		"unit_tasks": StateRecord.save_table(unit_tasks),
		"army_tasks": StateRecord.save_table(army_tasks),
		"army_task_next_id": army_task_next_id,
		"battle_events": encode_values(StateRecord.save_table(battle_events)),
		"day_resolution": encode_values(day_resolution.to_dict() if day_resolution != null else {}),
		"resume_speed": resume_speed,
		"military_rosters": StateRecord.save_table(military_rosters),
		"military_cohorts": StateRecord.save_table(military_cohorts),
		"military_events": StateRecord.save_table(military_events),
		"prisoner_batches": StateRecord.save_table(prisoner_batches),
		"prisoner_events": StateRecord.save_table(prisoner_events),
		"prisoner_proposals": StateRecord.save_table(prisoner_proposals),
		"unit_prize_gold": unit_prize_gold.duplicate(true),
		"battle_records": StateRecord.save_table(battle_records),
		"recruitment_projects": StateRecord.save_table(recruitment_projects),
		"military_migration": military_migration.to_dict() if military_migration != null else {},
		"town_losses": encode_values(StateRecord.save_list(town_losses)),
		"town_takes": encode_values(StateRecord.save_list(town_takes)),
		"sightings": encode_values(StateRecord.save_table(sightings)),
		"scout_log": encode_values(StateRecord.save_table(scout_log)),
		"foe_next_id": encode_values(foe_next_id),
		"army_roster": encode_values(StateRecord.save_table(army_roster)), "town_seat": town_seat.duplicate(true),
		"couriers": encode_values(StateRecord.save_list(couriers)),
		"war_drafts": encode_values(StateRecord.save_table(war_drafts)),
		# whole numbers and the player's own words only: written plain, so a
		# name shaped like the codec's "i5" stays a name (whole reads it back)
		"war_plans": war_plans.to_dict(),
		"army_groups": StateRecord.save_table(army_groups), "army_group_next_id": army_group_next_id,
		"army_group_log": encode_values(StateRecord.save_list(army_group_log)),
		"next_courier_id": encode_values(next_courier_id),
		"missives": encode_values(StateRecord.save_list(missives)),
		"next_missive_id": encode_values(next_missive_id),
		"missives_seen_id": encode_values(missives_seen_id),
		"wealth_tiers": encode_values(wealth_tiers.duplicate()),
		"town_stock": encode_values(StateRecord.save_table(town_stock)),
		"supply_lines": encode_values(StateRecord.save_table(supply_lines)),
		"hazards": encode_values(StateRecord.save_table(hazards)),
		"hazards_seeded": hazards_seeded,
		"law_decree": encode_values(StateRecord.save_table(law_decree)),
		"development": encode_values(development.duplicate(true)),
		"development_log": encode_values(StateRecord.save_list(development_log)),
		"law_in_force": encode_values(StateRecord.save_table(law_in_force)),
		"law_cooldown": encode_values(law_cooldown.duplicate(true)),
		"advice": encode_values(advice.duplicate()),
		"council_phase_kept": council_phase_kept,
		"forage_stripped": encode_values(forage_stripped.duplicate(true)),
		"grievance": encode_values(grievance.duplicate(true)),
		"conduct_marks": encode_values(conduct_marks.duplicate(true)),
	}
	if revolt != null:   # a reign without one saves no key for it
		saved["revolt"] = encode_values(revolt.to_dict())
	return saved

## The fields the save leaves out: caches, change keys and where a load came from.
const UNSAVED: Array[String] = ["hazards_rev", "contact_refused", "military_index",
	"cache", "commits", "loaded_save_version"]

## The fields that hold records (StateRecord): a typed table or list of them, or one. A copy
## holds the same records, never written again (StateRecord, "SHARING").
const RECORDS: Array[String] = ["military_cohorts", "military_rosters", "military_events", "prisoner_batches", "prisoner_events",
	"prisoner_proposals", "relationships", "sieges", "occupations", "town_walls", "companies", "arcs",
	"war_drafts", "war_plans", "recent_outcomes", "town_losses", "town_takes", "ai_hosts", "sightings", "pending_event", "debate", "inquiry", "month_report", "revolt",
	"recruitment_projects", "purse_month", "regiments", "foes", "battles", "supply_lines", "army_groups",
	"battle_orders", "unit_tasks", "army_tasks", "battle_events", "battle_records",
	"houses", "realms", "loans", "promises", "caught", "hazards", "town_stock", "manor_works", "king_state", "couriers", "missives",
	"knowledge", "source_trust", "claims", "agent_memory", "scout_log",
	"event_state", "law_decree", "law_in_force", "day_resolution", "military_migration",
	"territory_log", "world_log", "manor_log", "development_log", "army_group_log", "army_roster"]

## The fields that hold objects of other classes; `fingerprints` and `copy` take each by its name.
const OBJECTS: Array[String] = ["rng", "characters", "factions"]

## Field name -> a hash of its value, for every saved field (the kernel's write
## seal). Read from the live values, with nothing copied. An object hashes by
## identity, so the fields that hold objects hash each one's own fingerprint().
func fingerprints() -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	for p: Dictionary in get_property_list():
		var name: String = p["name"]
		if p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE and not name in UNSAVED:
			out[name] = 0 if name in OBJECTS \
				else StateRecord.fingerprint_of(get(name)) if name in RECORDS else hash(get(name))
	out["rng"] = rng.fingerprint() if rng != null else 0
	var parts: Array = []
	for id: Variant in characters:
		parts.append(id)
		parts.append((characters[id] as Character).fingerprint())
	out["characters"] = hash(parts)
	parts = []
	for faction: String in factions:
		parts.append(faction)
		parts.append(factions[faction].fingerprint())
	out["factions"] = hash(parts)
	return out

## An independent copy of this state, for a transaction (StateTx) or a
## what-if run: changing either leaves the other as it was. Saved fields are
## copied as they are held (no save round trip: invariant 7 fixes the save
## format, not how state is copied); the caches that are not saved start empty
## and every template metric is present, as in a loaded state. The tables of records
## (RECORDS) are its own, the records in them shared: from now on neither state writes
## them, a writer takes a clone (StateRecord.edit).
func copy() -> GameState:
	var s := GameState.new()
	for p: Dictionary in get_property_list():
		if not (p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE):
			continue
		var name: String = p["name"]
		if name in ["contact_refused", "military_index", "factions"]:   # caches; cloned below
			continue
		if name in RECORDS:
			s.set(name, StateRecord.hand_out(get(name)))
			continue
		var v: Variant = get(name)
		if v is Dictionary or v is Array:
			s.set(name, v.duplicate(true))
		elif not v is Object:
			s.set(name, v)
	var people := {}
	for id: Variant in characters:
		people[id] = (characters[id] as Character).clone()
	s.characters = people
	for faction: String in factions:
		s.factions[faction] = factions[faction].clone()
	s.rng = rng.clone() if rng != null else null
	s.hazards_rev = 0
	# every metric the template names is present, as from_dict guarantees
	for key: String in default_metrics().keys():
		if not s.metrics.has(key):
			s.metrics[key] = 0.0
	return s

static func from_dict(d: Dictionary) -> GameState:
	# Pre-versioning saves carry no field and count as version 1. A newer
	# save fails closed (null) rather than half-loading; push_warning (not
	# push_error) so the refusal path stays testable under run_tests.sh's
	# exact kernel-error count.
	if int(d.get("version", 1)) > SAVE_VERSION:
		push_warning("GameState: save version %d is newer than this build's %d"
			% [int(d.get("version", 1)), SAVE_VERSION])
		return null
	var s := GameState.new()
	s.loaded_save_version = int(d.get("version", 1))
	var under_way: Dictionary = decode_values(d.get("day_resolution", {}))
	StateRecord.load_table(whole(d.get("prisoner_batches", {})), s.prisoner_batches)
	StateRecord.load_table(whole(d.get("prisoner_events", {})), s.prisoner_events)
	StateRecord.load_table(whole(d.get("prisoner_proposals", {})), s.prisoner_proposals)
	s.unit_prize_gold = whole(d.get("unit_prize_gold", {}))
	StateRecord.load_table(whole(d.get("battle_records", {})), s.battle_records)
	StateRecord.load_table(whole(d.get("recruitment_projects", {})), s.recruitment_projects)
	var migration: Dictionary = whole(d.get("military_migration", {}))
	if migration.is_empty() and d.has("military_organization_version"):
		migration = {"import_main_v7": {
			"organization_version": decode_values(d.get("military_organization_version", 0)),
			"organization_pending": bool(d.get("military_migration_pending", false)),
			"unit_mapping": decode_values(d.get("military_unit_aliases", {})),
			"conflicts": decode_values(d.get("military_conflicts", []))}}
	var personnel := {"military_cohorts": d.get("military_cohorts", {}), "military_rosters": d.get("military_rosters", {}),
		"military_events": d.get("military_events", {})}
	var of_main_v7 := migration.has("import_main_v7")
	if of_main_v7:
		if d.has("military_migration"):
			migration = decode_values(d["military_migration"])
			of_main_v7 = migration.has("import_main_v7")
		personnel = decode_values(personnel)
	personnel = whole(personnel)
	StateRecord.load_table(personnel["military_cohorts"], s.military_cohorts)
	StateRecord.load_table(personnel["military_rosters"], s.military_rosters)
	StateRecord.load_table(personnel["military_events"], s.military_events)
	# The keys of the per-figure body layer the kernel no longer has (CLAUDE.md, "The
	# kernel stops at the regiment") are dropped from a save that still carries them.
	for key: String in ["body_version", "body_motion", "body_battle"]:
		migration.erase(key)
	if not migration.is_empty():
		s.military_migration = MilitaryMigration.new()
		s.military_migration.read(migration)
	for key: String in ["body_battle", "body_march"]:
		under_way.erase(key)
	# An older save kept two screen notes in the unfinished day:
	# its start (now the journal's "start") and the chosen speed (now
	# resume_speed).
	s.resume_speed = int(decode_values(d.get("resume_speed", under_way.get("ui_resume_speed", 0))))
	under_way.erase("ui_resume_speed")
	var old_start: Variant = under_way.get("ui_day_start", null)
	under_way.erase("ui_day_start")
	if old_start is Dictionary and under_way.get("journal", null) is Dictionary \
			and not (under_way["journal"] as Dictionary).has("start"):
		under_way["journal"]["start"] = old_start
	s.day_resolution = DayResolution.of_saved(under_way)
	s.map_id = String(d.get("map_id", ""))
	s.tick = int(decode_values(d["tick"]))
	s.day = clampi(int(decode_values(d.get("day", 1))), 1, Calendar.DAYS_PER_TICK)
	s.rng = Rng.from_dict(d["rng"])
	s.metrics = decode_values(d["metrics"])
	s.metrics.erase("road_income_bonus")   # a figure of older saves that nothing read (province_road)
	# A save written before a metric existed carries no key for it.
	# The template fills it in,
	# so no reader (the top bar's strip, the tick's settlement) has to guard.
	for key: String in default_metrics().keys():
		if not s.metrics.has(key):
			s.metrics[key] = 0.0
	# A save from before the count carries none: its first month is short.
	StateRecord.load_table(decode_values(d.get("purse_month", {})), s.purse_month)
	for id in d["characters"]:
		s.characters[id] = Character.from_dict(d["characters"][id])
		if s.loaded_save_version < 9:
			(s.characters[id] as Character).wrap_old_reasons()
	s.council = d["council"].duplicate()
	StateRecord.load_list(decode_values(d.get("relationships", [])), s.relationships)
	StateRecord.load_table(decode_values(d.get("knowledge", {})), s.knowledge)
	StateRecord.load_table(decode_values(d.get("source_trust", {})), s.source_trust)
	StateRecord.load_list(decode_values(d.get("claims", [])), s.claims)
	AgentMemory.load_all(decode_values(d.get("agent_memory", {})), s.agent_memory)
	s.player_setup = d.get("player_setup", {}).duplicate(true)
	# Saves before the king's physical journey carry no location; the kernel's load_campaign
	# seeds that missing state from the saved world's bound capital.
	s.king_state = King.from_dict(decode_values(d.get("king_state", {})))
	s.current_location = String(d.get("current_location", Location.DEFAULT))
	var decoded_cooldowns = decode_values(d["cooldowns"])
	for k in decoded_cooldowns:
		s.cooldowns[k] = int(decoded_cooldowns[k])
	StateRecord.load_list(decode_values(d["recent_outcomes"]), s.recent_outcomes)
	StateRecord.load_list(decode_values(d["promises"]), s.promises)
	s.event_state.read(decode_values(d.get("event_state", {})))
	var waiting: Dictionary = decode_values(d.get("pending_event", {}))
	if not waiting.is_empty():
		s.pending_event = PendingEvent.new()
		s.pending_event.read(waiting)
	var argued: Dictionary = decode_values(d.get("debate", {}))   # absent from an earlier save
	if not argued.is_empty():
		s.debate = CouncilDebate.new()
		s.debate.read(argued)
	var asked: Dictionary = decode_values(d.get("inquiry", {}))   # absent from an earlier save
	if not asked.is_empty():
		s.inquiry = Inquiry.new()
		s.inquiry.read(asked)
	var closed: Dictionary = decode_values(d.get("month_report", {}))   # absent from an earlier save
	if not closed.is_empty():
		s.month_report = TickReport.new()
		s.month_report.read(closed)
	s.heard_ids.assign(d.get("heard_ids", []))
	s.heard_all = bool(d.get("heard_all", false))
	# Saves written before territory could move carry neither key; an empty
	# override dict is exactly "everything still belongs to the pack".
	s.province_owner = d.get("province_owner", {}).duplicate()
	ChangeLog.read(decode_values(d.get("territory_log", [])), s.territory_log)
	if s.loaded_save_version < 10:
		ChangeLog.keep_sentences(s.territory_log)
	# Saves from before the ledger carry neither key: nothing has moved.
	s.world = decode_values(d.get("world", {}))
	ChangeLog.read(decode_values(d.get("world_log", [])), s.world_log)
	if s.loaded_save_version < 11:
		ChangeLog.keep_sentences(s.world_log)
	# Saves from before the manor system carry none of these: nothing moved.
	s.manor_owner = d.get("manor_owner", {}).duplicate()
	s.manor_province = d.get("manor_province", {}).duplicate()
	s.manor_buildings = d.get("manor_buildings", {}).duplicate(true)
	for province: String in d.get("province_road", {}):
		s.province_road[province] = int(d["province_road"][province])
	s.manor_focus = whole(d.get("manor_focus", {}))
	# Saves from before the war workshops carry no key: every workshop runs
	# in full (WorkshopSystem.rate_of's own default).
	s.workshop_rate = decode_values(d.get("workshop_rate", {}))
	# Saves from before governors could be reassigned or skim carry none of
	# these: every flow runs at its seat holder, honestly, with no record.
	s.governors = d.get("governors", {}).duplicate(true)
	s.skims.assign(_migrate_skims(decode_values(d.get("skims", {}))))
	CaughtSkim.load_saved(decode_values(d.get("caught", {})), s.caught)
	s.records = decode_values(d.get("records", {}))
	if s.loaded_save_version < 12:
		for who: Variant in s.records:
			s.records[who] = (s.records[who] as Array).map(
				func(line: Variant) -> Variant: return Msg.legacy(String(line)) if line is String else line)
	ManorWork.load_saved(decode_values(d.get("manor_works", {})), s.manor_works)
	# Saves from before buildings ate carry none: nothing stands idle.
	s.idle_buildings = d.get("idle_buildings", {}).duplicate(true)
	# Saves from before the trade routes carry none: every route is open.
	s.closed_routes = (d.get("closed_routes", []) as Array).duplicate()
	# Saves from before the factor's price moved carry none: his barns are empty.
	s.factor_stock.assign(decode_values(d.get("factor_stock", {})))
	ChangeLog.read(decode_values(d.get("manor_log", [])), s.manor_log)
	if s.loaded_save_version < 10:
		ChangeLog.keep_sentences(s.manor_log)
	# Saves from before the house purses carry none: HouseContract.ensure seeds them on load.
	StateRecord.load_table(decode_values(d.get("houses", {})), s.houses)
	# Saves from before the foreign standing carry none: ForeignCourts.ensure seeds them on load.
	StateRecord.load_table(decode_values(d.get("realms", {})), s.realms)
	# Saves from before the crown's loans carry none: it owes nothing.
	StateRecord.load_list(decode_values(d.get("loans", [])), s.loans)
	s.loan_next_id = int(d.get("loan_next_id", 0))
	# Saves from before the aids carry none: nothing has been asked.
	s.aids_asked.assign(decode_values(d.get("aids_asked", [])))
	s.aids_outside.assign(decode_values(d.get("aids_outside", [])))
	s.factions = factions_from_dict(d.get("factions", {}))
	if d.has("revolt"):
		s.revolt = Revolt.new()
		s.revolt.read(decode_values(d["revolt"]))
	StateRecord.load_table(whole(d.get("arcs", {})), s.arcs)   # absent from an earlier save
	StateRecord.load_table(__without_bodies(decode_values(d.get("regiments", {}))), s.regiments)
	Regiment.count_deserters(s, personnel["military_events"])
	# Saves from before the raiders carry none of these: no foe in the field.
	StateRecord.load_table(__without_bodies(decode_values(d.get("foes", {}))), s.foes)
	StateRecord.load_table(decode_values(d.get("ai_hosts", {})), s.ai_hosts)
	StateRecord.load_table(decode_values(d.get("sieges", {})), s.sieges)
	s.siege_next_id = int(d.get("siege_next_id", 0))
	StateRecord.load_table(decode_values(d.get("occupations", {})), s.occupations)
	StateRecord.load_table(d.get("companies", {}), s.companies)
	# Saves from before the crown could wall a town carry none: every town has the pack's works.
	StateRecord.load_table(decode_values(d.get("town_walls", {})), s.town_walls)
	var fought: Array = decode_values(d.get("battles", []))
	for battle: Variant in fought:
		if battle is Dictionary:
			for key: String in ["body_version", "body_round", "body_round_plan"]:
				battle.erase(key)
			# The version-7 import refuses a battle still being fought with no list for a side; only
			# the saved row can say, and a record reads it as an empty side.
			if of_main_v7 and not bool(battle.get("ended", false)) \
					and not bool(battle.get("finished", false)) \
					and not Battle.lists_sides(battle):
				s.military_migration.import_main_v7.sideless_battle = true
	StateRecord.load_list(fought, s.battles)
	s.battle_aliases = whole(d.get("battle_aliases", {}))   # older saves: none merged
	StateRecord.load_table(whole(d.get("battle_orders", {})), s.battle_orders)
	StateRecord.load_table(whole(d.get("unit_tasks", {})), s.unit_tasks)
	StateRecord.load_table(whole(d.get("army_tasks", {})), s.army_tasks)
	s.army_task_next_id = int(d.get("army_task_next_id", 0))
	StateRecord.load_table(decode_values(d.get("battle_events", {})), s.battle_events)
	# Saves from before defeat carry no losses.
	StateRecord.load_list(decode_values(d.get("town_losses", [])), s.town_losses)
	StateRecord.load_list(decode_values(d.get("town_takes", [])), s.town_takes)
	# Saves from before the crown's sight carry no ghosts.
	StateRecord.load_table(decode_values(d.get("sightings", {})), s.sightings)
	StateRecord.load_table(decode_values(d.get("scout_log", {})), s.scout_log)
	s.foe_next_id = int(decode_values(d.get("foe_next_id", 0)))
	# An old save kept the rows as the pack's text; Unit reads it as the type of each field.
	StateRecord.load_table(decode_values(d.get("army_roster", {})), s.army_roster)
	s.town_seat = (d.get("town_seat", {}) as Dictionary).duplicate(true)
	# Saves from before the couriers carry neither key: no one is on the road.
	Courier.load_all(decode_values(d.get("couriers", [])), s.couriers)
	StateRecord.load_table(decode_values(d.get("war_drafts", {})), s.war_drafts)
	# Saves from before the plans carry none.
	s.war_plans.read(whole(d.get("war_plans", {})))
	s.next_courier_id = int(decode_values(d.get("next_courier_id", 0)))
	# Saves from before the armies carry none: no groups (plain, like war_plans).
	StateRecord.load_table(whole(d.get("army_groups", {})), s.army_groups)
	s.army_group_next_id = int(whole(d.get("army_group_next_id", 0)))
	ChangeLog.read(decode_values(whole(d.get("army_group_log", []))), s.army_group_log)   # an older save has it plain
	if s.loaded_save_version < 12:
		ChangeLog.keep_sentences(s.army_group_log)
	# Saves from before the Missive board carry neither key: an empty board.
	Missive.load_all(decode_values(d.get("missives", [])), s.missives)
	s.next_missive_id = int(decode_values(d.get("next_missive_id", 0)))
	# Saves from before the seen mark: every letter they hold counts as seen.
	s.missives_seen_id = int(decode_values(d.get("missives_seen_id", s.next_missive_id)))
	# Saves from before the tiers were state carry none: the kernel's load_campaign
	# computes them once from the loaded state (Intel.ensure_wealth_tiers).
	s.wealth_tiers = decode_values(d.get("wealth_tiers", {}))
	# Saves from before the town stores carry none: TownStores.ensure seeds
	# them from the pools on load (the kernel's load_campaign).
	StateRecord.load_table(decode_values(d.get("town_stock", {})), s.town_stock)
	# Saves from before the supply lines carry none.
	StateRecord.load_table(decode_values(d.get("supply_lines", {})), s.supply_lines)
	# Saves from before the hazards were state carry neither key: the kernel's load_campaign
	# seeds them once at the save's own tick (Hazards.ensure).
	StateRecord.load_table(decode_values(d.get("hazards", {})), s.hazards)
	s.hazards_seeded = bool(d.get("hazards_seeded", false))
	# Saves from before the laws carry none: the kernel's load_campaign seeds them from
	# the metrics (LawSystem.ensure).
	StateRecord.load_table(decode_values(d.get("law_decree", {})), s.law_decree)
	s.development = decode_values(d.get("development", {}))
	ChangeLog.read(decode_values(d.get("development_log", [])), s.development_log)
	if s.loaded_save_version < 12:
		ChangeLog.keep_sentences(s.development_log)
	StateRecord.load_table(decode_values(d.get("law_in_force", {})), s.law_in_force)
	s.law_cooldown = decode_values(d.get("law_cooldown", {}))
	s.advice = decode_values(d.get("advice", {}))
	s.council_phase_kept = String(d.get("council_phase_kept", ""))
	s.forage_stripped = decode_values(d.get("forage_stripped", {}))
	s.grievance = decode_values(d.get("grievance", {}))
	s.conduct_marks = decode_values(d.get("conduct_marks", {}))
	if s.loaded_save_version < 13:
		s.__mark_the_held()
	return s


## An older save's flags of who is held, as marks on the people (HELD_BY_FLAG). The preacher was
## in a cell without having left the court; the others' own beats said so.
func __mark_the_held() -> void:
	for flag: String in HELD_BY_FLAG:
		if not flag in event_state.flags:
			continue
		EventState.edit_of(self).drop_flag(flag)
		var who: Character = characters.get(HELD_BY_FLAG[flag])
		if who == null:
			continue
		who.hold(true)
		if flag == "c0_cassian_held" and not Character.LEFT_COURT in who.flags:
			who.flags.append(Character.LEFT_COURT)


## The saved rows of a table of regiments without the keys of the retired figure model.
static func __without_bodies(rows: Dictionary) -> Dictionary:
	for entry: Variant in rows.values():
		if entry is Dictionary:
			entry.erase("body_groups")
			entry.erase("body_reconciliation")
	return rows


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
		"grain": 0.0,  # the CIVIL pool; the key stays for its readers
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
		"grain_ration": 0.0,
	}
