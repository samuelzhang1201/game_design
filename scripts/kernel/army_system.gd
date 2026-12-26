class_name ArmySystem
extends RefCounted
const Quality := preload("res://scripts/kernel/military_quality.gd")
## The player's regiments as more than a headcount: morale, wounded,
## supplies and a hidden training value, stored in GameState.regiments,
## moved once a month by settle_month — but for the supplies, eaten a
## DAY at a time by ArmyStores.eat_day. Every number is a whole number
## and every rate is data (army/balance.csv army_*).

## The army as it stands: the
## campaign's roster, else — no state, or a state with none — the pack's split.
static func roster(repo: DataRepository, state: GameState = null) -> Dictionary[String, Unit]:
	if state != null and not state.army_roster.is_empty():
		return state.army_roster
	return ArmySplit.roster_of(repo)

## Units in the order the lists show them: the royal household, the royal
## train, then each regiment's units together (by the regiment's code) in
## arm order, then the rest (the fleets) by code.
static func ordered(repo: DataRepository, state: GameState, codes: Array) -> Array:
	var arm_at: Dictionary = {}
	for arm in repo.arm_rules:
		if repo.arm_rules[arm].split != null:
			arm_at[arm] = arm_at.size()
	var key := func(c: String) -> String:
		var r := Units.row(repo, c, state)
		var rank := 3
		if r.is_royal:
			rank = 0
		elif r.parent_code == "" and not r.is_naval:
			rank = 1
		elif r.parent_code != "":
			rank = 2
		return "%d|%s|%02d|%s" % [rank, r.parent_code,
			int(arm_at.get(Units.arm_of(repo, r), 99)), c]
	var keys: Dictionary = {}   # each unit's key once, not once a comparison
	for c: String in codes:
		keys[c] = key.call(c)
	var out := codes.duplicate()
	out.sort_custom(func(a: String, b: String) -> bool: return keys[a] < keys[b])
	return out

## Equipment capacity is a preview, never the current personnel balance.
static func personnel_capacity(repo: DataRepository, reg: Unit) -> int:
	return MilitaryRoster.unit_capacity(repo, reg)

static func headcount(repo: DataRepository, reg: Unit) -> int:
	return personnel_capacity(repo, reg)

## Null state explicitly previews full equipment capacity. A real state with
## no personnel record has no available troops; legacy counters cannot refill it.
static func fit_count(repo: DataRepository, state: GameState, code: String) -> int:
	return personnel_capacity(repo, Units.row(repo, code)) if state == null else MilitaryRoster.fit(state, code)

static func living_count(repo: DataRepository, state: GameState, code: String) -> int:
	return personnel_capacity(repo, Units.row(repo, code)) if state == null else MilitaryRoster.living(state, code)

static func wounded_count(_repo: DataRepository, state: GameState, code: String) -> int:
	return 0 if state == null else MilitaryRoster.living(state, code) - MilitaryRoster.fit(state, code)

## The men still under the banner: `heads` less the dead and the deserted of
## a regiment's state `st`, never below 0.
static func under_arms(heads: int, st: Dictionary) -> int:
	return maxi(0, heads - maxi(0, int(st.get("dead", 0))) - maxi(0, int(st.get("deserted", 0))) - maxi(0, int(st.get("captured_current", 0))))

## Live people by arm; mixed legacy units attribute unspecified losses proportionally.
static func personnel_by_arm(repo: DataRepository, state: GameState, realm: String) -> Dictionary:
	var arms := repo.arms.keys()
	var counts: Dictionary = {}
	for arm: String in arms:
		counts[arm] = 0
	for reg_row: Unit in Units.regiments_of(repo, realm, state):
		var code := reg_row.regiment_code
		var people := living_count(repo, state, code)
		var weights: Array = []
		for arm: String in arms:
			weights.append(reg_row.men(arm) * repo.arms[arm].crew)
		var shares := MilitaryRoster.apportion(weights, people)
		for i in arms.size():
			counts[arms[i]] += int(shares[i])
	return counts


## A regiment's STRENGTH: its fit men (headcount less the wounded, the dead and the deserted)
## per mille of its headcount — what its WAR ROOM piece shows (full, depleted,
## remnant: WarFolio.figures). A regiment that is not the player's has no state and
## reads as it would start (full); one with no one under arms is 0.
static func fit_permille(repo: DataRepository, state: GameState, code: String) -> int:
	var reg := Units.row(repo, code, state)
	var heads := headcount(repo, reg)
	if heads <= 0:
		return 0
	@warning_ignore("integer_division")  # whole per-mille
	return fit_count(repo, state, code) * 1000 / heads

## What a regiment starts a campaign with: army_start_supply_days of its use,
## in whole supplies rounded UP, so the days in hand read the days it was given
## (rounded down, a fresh regiment showed 19 of its 20).
@warning_ignore("integer_division")  # whole supplies
static func starting_state(repo: DataRepository, reg: Unit, state: GameState = null) -> Regiment:
	var home := MapCoords.pack_to_metres(repo, Vector2(float(reg.x), float(reg.y)))
	var start_days := int(repo.bal("army_start_supply_days"))
	var r := Regiment.new()
	r.morale = int(repo.bal("army_start_morale"))
	@warning_ignore("integer_division")
	r.supplies = (ArmyStores.supply_use(repo, reg, state) * start_days + Calendar.DAYS_PER_TICK - 1) / Calendar.DAYS_PER_TICK
	r.carry_days = int(repo.bal("army_carry_default_days"))
	r.training = int(repo.bal("army_start_training"))
	r.x_m = home.x
	r.y_m = home.y
	r.dest_x_m = home.x
	r.dest_y_m = home.y
	r.order = ORDER_STANDBY
	r.stance = STANCE_DEFAULT
	r.camp_town = reg.camp_town
	return r

## Seeds every regiment of the player's realm that has no state yet — a new
## campaign, and an old save at its next settlement.
static func ensure(repo: DataRepository, state: GameState) -> void:
	for reg: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		var code := reg.regiment_code
		if not state.regiments.has(code):
			state.regiments[code] = starting_state(repo, reg, state)
			continue
		# A save written before the march existed has morale but no position:
		# seat it where the pack put it, standing.
		# (A key the save lacks reads at rest: no point, no load, no stance.)
		var entry: Regiment = state.regiments[code]
		if entry.order == "":
			entry = Regiment.edit_of(state, code)
			var home := MapCoords.pack_to_metres(repo, Vector2(float(reg.x), float(reg.y)))
			entry.x_m = home.x
			entry.y_m = home.y
			entry.dest_x_m = home.x
			entry.dest_y_m = home.y
			entry.order = ORDER_STANDBY
		# A save from before the carried load: the default load, and no more
		# than the most a train can carry.
		if entry.carry_days == 0:
			entry = Regiment.edit_of(state, code)
			entry.carry_days = int(repo.bal("army_carry_default_days"))
			entry.supplies = mini(entry.supplies, ArmyStores.max_units(repo, ArmyStores.supply_use(repo, reg, state)))
		# A save from before the battle stances: every regiment stood steady.
		if entry.stance == "":
			Regiment.edit_of(state, code).stance = STANCE_DEFAULT


## Wounded who return to the ranks in a month: a share, at least one while
## any are wounded.
static func wound_recovery(repo: DataRepository, wounded: int) -> int:
	if wounded <= 0:
		return 0
	@warning_ignore("integer_division")  # whole heads back in the ranks
	return maxi(1, wounded * int(repo.bal("army_wound_recovery_permille")) / 1000)

## The month's end for every regiment of the player's realm, in code order:
## wounded return, morale drifts toward its month_mark, training grows. The
## supplies are not spent here: eat_day eats the month a day at a
## time, so the stores fall under the player's eyes.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	recover_month(repo, state)
	ensure(repo, state)
	var codes := state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null:
			continue
		var marker := "army_month:" + code
		if not state.military_rosters.has(code) or int(state.conduct_marks.get(marker, -1)) == state.tick:
			continue
		state.conduct_marks[marker] = state.tick
		var mark := month_mark(repo, state, code)
		var entry := Regiment.edit_of(state, code)
		if not reg.is_naval:
			entry.morale = ArmyStores.drift_morale(entry.morale, mark, int(repo.bal("army_morale_drift_per_month")))
		entry.training = mini(100, entry.training + int(repo.bal("army_training_per_month")))

## The morale a land regiment drifts toward this month, 0..100. It reads the
## stores in hand as the month turns, after the supply lines refilled them and
## before the month is eaten. Only the unit holding a town's seat earns the
## garrison's bonus; one camped round the town is fed by it but is not behind
## its walls. The camp laws it follows add their mark, and a regiment the
## crown left unpaid (owed_months > 0) army_morale_unpaid_mark
## (ECONOMY_SYSTEM.md §8).
static func month_mark(repo: DataRepository, state: GameState, code: String) -> int:
	var entry: Regiment = state.regiments[code]
	var use := ArmyStores.supply_use(repo, Units.row(repo, code, state), state)
	var unpaid := int(repo.bal("army_morale_unpaid_mark")) if entry.house_service.owed_months > 0 else 0
	return clampi(ArmyStores.morale_mark(repo, ArmyStores.supply_score(repo, entry.supplies, use),
		ArmySeats.seated_in(repo, state, code) != "") + LawEffects.unit_mark(repo, state, code) + unpaid, 0, 100)

## Recovery includes personnel not deployed into regiments/foes. A zero-wound
## month is consumed too, so later wounds cannot be healed by replaying it.
static func recover_month(repo: DataRepository, state: GameState) -> void:
	var codes := state.military_rosters.keys()
	codes.sort()
	for code: String in codes:
		var marker := "recovery:" + code
		if int(state.conduct_marks.get(marker, -1)) == state.tick:
			continue
		var restored := wound_recovery(repo, wounded_count(repo, state, code))
		if restored > 0:
			var battle := Battle.of(state, code)
			if battle != null and battle.pending_round != null: continue
			var result := MilitaryRoster.transfer_units(repo, state, "recovery:%d:%s" % [state.tick, code],
				[MenMove.OfUnit.new(code, "wounded", "fit", restored)], Msg.make("army.personnel.wound_recovery", {"regiment": code}))
			if not result.is_ok(): continue
		state.conduct_marks[marker] = state.tick


## The realm a unit serves: its row's kingdom ("" for an unknown unit). The
## crown's regiments are the player realm's, the raider's the raider realm's.
static func realm_of(repo: DataRepository, code: String, state: GameState = null) -> String:
	return Units.realm_of(repo, code, state)

## The training grade a hidden training value shows as: its mirrored cell (a message).
static func training_grade(repo: DataRepository, training: int) -> Variant:
	for grade in repo.army_training_grades:
		if training > grade.above:
			return grade.named()
	return "" if repo.army_training_grades.is_empty() else repo.army_training_grades[-1].named()

## Strong, Average or Weak: the regiment's defending power over the mean of
## the player's regiments of the same kind (land or fleet). A kind of one is
## Average.
static func strength_grade(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var reg := Units.row(repo, code, state)
	if reg == null:
		return Msg.ok()
	var naval := reg.is_naval
	var sum := 0
	var n := 0
	for r: Unit in Units.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if (r.is_naval) != naval:
			continue
		sum += ArmyPower.power(repo, state, r.regiment_code, "defend")
		n += 1
	if n <= 1 or sum <= 0:
		return Msg.make("army.strength.average")
	@warning_ignore("integer_division")  # whole per-mille ratio against the mean
	var ratio := ArmyPower.power(repo, state, code, "defend") * 1000 * n / sum
	if ratio >= int(repo.bal("army_strong_ratio_permille")):
		return Msg.make("army.strength.strong")
	if ratio <= int(repo.bal("army_weak_ratio_permille")):
		return Msg.make("army.strength.weak")
	return Msg.make("army.strength.average")


## Readiness per mille: the weighted mean (balance army_speed_w_*) of the arm
## (always 1000), supplies (a supply_score), morale x 10 and training x 10.
static func readiness_permille(repo: DataRepository, supply_permille: int, morale: int,
		training: int) -> int:
	var wa := int(repo.bal("army_speed_w_arm"))
	var ws := int(repo.bal("army_speed_w_supply"))
	var wm := int(repo.bal("army_speed_w_morale"))
	var wt := int(repo.bal("army_speed_w_training"))
	var total := wa + ws + wm + wt
	if total <= 0:
		return 1000
	@warning_ignore("integer_division")  # the weighted mean, whole per-mille
	return (wa * 1000 + ws * clampi(supply_permille, 0, 1000)
		+ wm * clampi(morale, 0, 100) * 10 + wt * clampi(training, 0, 100) * 10) / total


## The two bars over a regiment on the map (red the readiness, yellow
## the strategic supplies), per mille: Vector2i(readiness,
## days in hand over the carried load, stores_permille — it falls every day). A
## regiment that is not the player's has no state, and reads as it would
## start (dev mode shows every realm's).
static func bars_of(repo: DataRepository, state: GameState, code: String) -> Vector2i:
	var reg := Units.row(repo, code, state)
	if reg == null:
		return Vector2i.ZERO
	var st := Units.record_or_start(repo, state, code)
	if st == null:
		st = starting_state(repo, reg)
	var use := ArmyStores.supply_use(repo, reg, state)
	var supply := ArmyStores.supply_score(repo, st.supplies, use)
	return Vector2i(readiness_permille(repo, supply, st.morale, st.training),
		ArmyStores.stores_permille(repo, st.supplies, use, ArmyStores.carry_of(repo, st)))


## --- Orders ---------------------------------------------

## STANDBY is a column under no order: at the campaign's start. GARRISON is the
## order to hold the ground: a march that ARRIVES garrisons where it stops,
## and ARMY_GARRISON halts a column into one
## (a garrison stands behind the shield, the spear laid over it). The
## 3D piece plays one clip each.
const ORDER_STANDBY := "standby"
const ORDER_GARRISON := "garrison"
const ORDER_MARCH := "march"
## The battle stance (data/battle/battle_stances.csv) a regiment starts with and an
## old save's regiments read as; ARMY_STANCE changes it by courier.
const STANCE_DEFAULT := "steady"


## The roster units a raid_hosts row raises, in code order: each entry of its
## `regiments` (the pack's regiment codes of the raider realm) is that unit
## when the roster has one by the code, else every LAND unit split from it
## (`parent_code`, ArmySplit: its foot, archers and horse; its guns are in its
## kingdom's royal train, which no host takes). An entry the roster does not
## know is left out; no unit is raised twice.
static func host_units(repo: DataRepository, state: GameState, host: RaidHost) -> Array:
	var all := roster(repo, state)
	var codes := all.keys()
	codes.sort()
	var out: Array = []
	for entry in host.regiments:
		var found: Array = []
		if all.has(entry):
			found.append(entry)
		else:
			for c: String in codes:
				var r: Unit = all[c]
				if r.parent_code == entry and not r.is_naval:
					found.append(c)
		for c: String in found:
			if not c in out:
				out.append(c)
	out.sort()
	return out


## The host's foes that can still fight: land regiments with fit men
## (fit_count > 0), in code order.
static func live_regiments(repo: DataRepository, state: GameState, host_code: String) -> Array:
	var out: Array = []
	for c: String in HostMind.regiments_of(state, host_code):
		var reg := Units.row(repo, c, state)
		if reg == null or reg.is_naval:
			continue
		if fit_count(repo, state, c) > 0:
			out.append(c)
	return out


## The month's toll on the crown's land regiments standing in an active
## hazard: its kind's wounds_permille of the fit heads (whole, never past the
## headcount) and its morale, each reported with its reason. Code order. The
## news are messages.
static func settle_hazards(repo: DataRepository, state: GameState) -> Array:
	var news: Array = []
	var codes: Array = state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval or not state.military_rosters.has(code):
			continue
		for id: String in Hazards.at_point(repo, state, Units.position_of(repo, state, reg)):
			var marker := "hazard:" + code + ":" + id
			if int(state.conduct_marks.get(marker, -1)) == state.tick:
				continue
			var h := state.hazards[id]
			var k := Hazards.kind_of(repo, h.kind)
			var fit := fit_count(repo, state, code)
			@warning_ignore("integer_division")  # whole heads
			var lost := fit * k.wounds_permille / 1000
			if lost > 0:
				var result := MilitaryRoster.transfer_units(repo, state, "hazard:%d:%s:%s" % [state.tick, code, id],
					[MenMove.OfUnit.new(code, "fit", "wounded", lost)], Msg.make("army.personnel.hazard_wounds", {"hazard": h.label}))
				if not result.is_ok():
					continue
				# a hazard we do not know is felt, never named
				var what := Msg.make("hazard.news.the", {"hazard": h.label}) if Hazards.known(repo, state, id) \
					else Msg.make("hazard.news.trouble")
				news.append(Msg.make("hazard.news.wounds", {"regiment": code, "lost": lost, "what": what}))
			state.conduct_marks[marker] = state.tick
			# the month's drift toward the supply mark gives back more than this
			# takes, so the regiment is HELD lower while it stands here: no news
			var entry := Regiment.edit_of(state, code)
			entry.morale = clampi(entry.morale + k.morale, 0, 100)
	return news
