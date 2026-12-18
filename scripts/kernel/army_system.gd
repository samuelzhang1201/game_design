class_name ArmySystem
extends RefCounted
const Quality := preload("res://scripts/kernel/military_quality.gd")
## The player's regiments as more than a headcount (spec
## docs/superpowers/specs/2026-09-17-regiment-state-design.md): morale,
## wounded, supplies and a hidden training value, stored in
## GameState.regiments, moved once a month by settle_month — but for the
## supplies, eaten a DAY at a time by ArmyStores.eat_day (军事单位的补给
## 要每天都在以一定速率减少). Every number is a whole number and every rate is
## data (army/balance.csv army_*).

## The army as it stands (spec 2026-10-07-army-split-and-ground §2.4): the
## campaign's roster, else — no state, or a state with none — the pack's split.
static func roster(repo: DataRepository, state: GameState = null) -> Dictionary:
	if state != null and not state.army_roster.is_empty():
		return state.army_roster
	return ArmySplit.roster_of(repo)

## Units in the order the lists show them (spec 2026-10-07-army-split-and-
## ground §5.5): the royal household, the royal train, then each regiment's
## units together (by the regiment's code) in arm order, then the rest (the
## fleets) by code.
static func ordered(repo: DataRepository, state: GameState, codes: Array) -> Array:
	var arm_at: Dictionary = {}
	for i in repo.army_split.size():
		arm_at[String(repo.army_split[i]["arm"])] = i
	var key := func(c: String) -> String:
		var r := Units.row(repo, c, state)
		var rank := 3
		if String(r.get("is_royal", "0")) == "1":
			rank = 0
		elif String(r.get("parent_code", "")) == "" and String(r.get("is_naval", "0")) == "0":
			rank = 1
		elif String(r.get("parent_code", "")) != "":
			rank = 2
		return "%d|%s|%02d|%s" % [rank, r.get("parent_code", ""),
			int(arm_at.get(MapRegiments.regiment_arm(repo, r), 99)), c]
	var out := codes.duplicate()
	out.sort_custom(func(a: String, b: String) -> bool: return key.call(a) < key.call(b))
	return out

## Equipment capacity is a preview, never the current personnel balance.
static func personnel_capacity(repo: DataRepository, reg: Dictionary) -> int:
	return MilitaryRoster.personnel_capacity(repo, reg)

static func headcount(repo: DataRepository, reg: Dictionary) -> int:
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
	var arms := repo.world_table("military", "unit_types").keys()
	var counts: Dictionary = {}
	for arm: String in arms:
		counts[arm] = 0
	for reg_row: Dictionary in MapRegiments.regiments_of(repo, realm, state):
		var code := String(reg_row["regiment_code"])
		var people := living_count(repo, state, code)
		var weights: Array = []
		for arm: String in arms:
			weights.append(int(float(reg_row.get(arm, 0))) * int(repo.world_row("military", "unit_types", arm).get("crew", 0)))
		var shares := BattleRounds.apportion(weights, people)
		for i in arms.size():
			counts[arms[i]] += int(shares[i])
	return counts


## The men able to fight: `heads` less the wounded, the dead and the deserted
## of a regiment's state `st` (a state with no `dead` or `deserted`, an old
## save's, has none), never below 0.
## The pack's headcount is immutable, so the dead are a count beside it.
static func fit_heads(heads: int, st: Dictionary) -> int:
	return maxi(0, heads - maxi(0, int(st.get("wounded", 0))) - maxi(0, int(st.get("dead", 0))) - maxi(0, int(st.get("deserted", 0))) - maxi(0, int(st.get("captured_current", 0))))

## A regiment's STRENGTH: its fit men (headcount less the wounded, the dead and the deserted)
## per mille of its headcount — what its piece shows (满员 / 减员 /
## 残兵, Map3DFormation). A regiment that is not the player's has no state and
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
static func starting_state(repo: DataRepository, reg: Dictionary, state: GameState = null) -> Dictionary:
	var home := ArmyRoute.pack_to_metres(repo, Vector2(float(reg.get("x", 0)), float(reg.get("y", 0))))
	var start_days := int(repo.bal("army_start_supply_days"))
	@warning_ignore("integer_division")
	return {
		"morale": int(repo.bal("army_start_morale")),
		"wounded": 0,
		"dead": 0,
		"supplies": (ArmyStores.supply_use(repo, reg, state) * start_days + Calendar.DAYS_PER_TICK - 1) / Calendar.DAYS_PER_TICK,
		"carry_days": int(repo.bal("army_carry_default_days")),
		"training": int(repo.bal("army_start_training")),
		"x_m": home.x,
		"y_m": home.y,
		"dest_x_m": home.x,
		"dest_y_m": home.y,
		"order": ORDER_STANDBY,
		"stance": STANCE_DEFAULT,
		"camp_town": String(reg.get("camp_town", "")),
	}

## Seeds every regiment of the player's realm that has no state yet — a new
## campaign, and an old save at its next settlement.
static func ensure(repo: DataRepository, state: GameState) -> void:
	for reg: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		var code := String(reg["regiment_code"])
		if not state.regiments.has(code):
			state.regiments[code] = starting_state(repo, reg, state)
			continue
		# A save written before the march existed has morale but no position:
		# seat it where the pack put it, standing.
		var entry: Dictionary = state.regiments[code]
		if not entry.has("x_m"):
			var home := ArmyRoute.pack_to_metres(repo, Vector2(float(reg.get("x", 0)), float(reg.get("y", 0))))
			entry["x_m"] = home.x
			entry["y_m"] = home.y
			entry["dest_x_m"] = home.x
			entry["dest_y_m"] = home.y
			entry["order"] = ORDER_STANDBY
		# A save from before the carried load (spec 2026-10-07-army-supply-lines
		# §6): the default load, and no more than the most a train can carry.
		if not entry.has("carry_days"):
			entry["carry_days"] = int(repo.bal("army_carry_default_days"))
			entry["supplies"] = mini(int(entry["supplies"]), ArmyStores.max_units(repo, ArmyStores.supply_use(repo, reg, state)))
		# A save from before the battle stances (spec 2026-10-07-enemy-ai-and-
		# battle §4.4): every regiment stood steady.
		if not entry.has("stance"):
			entry["stance"] = STANCE_DEFAULT

## True for a regiment of the raider realm in the field (GameState.foes).
static func is_foe(state: GameState, code: String) -> bool:
	return state != null and state.foes.has(code)

## Wounded who return to the ranks in a month: a share, at least one while
## any are wounded.
static func wound_recovery(repo: DataRepository, wounded: int) -> int:
	if wounded <= 0:
		return 0
	@warning_ignore("integer_division")  # whole heads back in the ranks
	return maxi(1, wounded * int(repo.bal("army_wound_recovery_permille")) / 1000)

## The month's end for every regiment of the player's realm, in code order:
## the month's pay (ArmyPay.settle_month) and its arrears (ArmyPay.settle_arrears),
## wounded return, morale drifts toward its month_mark, training grows. The
## supplies are not spent here: eat_day eats the month a day at a
## time, so the stores fall under the player's eyes.
static func settle_month(repo: DataRepository, state: GameState) -> void:
	ArmyPay.settle_month(repo, state)
	ArmyPay.settle_arrears(repo, state)
	recover_month(repo, state)
	ensure(repo, state)
	var codes := state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg.is_empty():
			continue
		var marker := "army_month:" + code
		if not state.military_rosters.has(code) or int(state.conduct_marks.get(marker, -1)) == state.tick:
			continue
		var entry: Dictionary = state.regiments[code]
		state.conduct_marks[marker] = state.tick
		if String(reg.get("is_naval", "0")) != "1":
			entry["morale"] = ArmyStores.drift_morale(int(entry["morale"]), month_mark(repo, state, code),
				int(repo.bal("army_morale_drift_per_month")))
		entry["training"] = mini(100, int(entry["training"]) + int(repo.bal("army_training_per_month")))

## The morale a land regiment drifts toward this month, 0..100. It reads the
## stores in hand as the month turns, after the supply lines refilled them and
## before the month is eaten. Only the unit holding a town's seat earns the
## garrison's bonus; one camped round the town is fed by it but is not behind
## its walls (spec 2026-10-07-army-split-and-ground §4.1). The camp laws it
## follows add their mark (laws spec §4.1), and a regiment the crown left
## unpaid (owed_months > 0) army_morale_unpaid_mark (ECONOMY_SYSTEM.md §8).
static func month_mark(repo: DataRepository, state: GameState, code: String) -> int:
	var entry: Dictionary = state.regiments[code]
	var use := ArmyStores.supply_use(repo, Units.row(repo, code, state), state)
	var unpaid := int(repo.bal("army_morale_unpaid_mark")) if int(entry.get("owed_months", 0)) > 0 else 0
	return clampi(ArmyStores.morale_mark(repo, ArmyStores.supply_score(repo, int(entry["supplies"]), use),
		ArmyGround.seated_in(repo, state, code) != "") + LawEffects.unit_mark(repo, state, code) + unpaid, 0, 100)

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
			var battle := BattleSystem.battle_of(state, code)
			if not (battle.get("pending_round", {}) as Dictionary).is_empty(): continue
			# in a battle the transfer and the battle's regrouping land together
			var tx: StateTx = null if battle.is_empty() else StateTx.begin(state)
			var candidate := state if tx == null else tx.work
			var result := MilitaryRoster.transfer_units(repo, candidate, "recovery:%d:%s" % [state.tick, code],
				[{"unit_code": code, "from": "wounded", "to": "fit", "count": restored}], Msg.make("army.personnel.wound_recovery", {"regiment": code}))
			if result.has("error"):
				if tx != null: tx.rollback()   # in a loop: undo now, not when `tx` is next reassigned
				continue
			if not battle.is_empty():
				var proposed := BattleSystem.battle_of(candidate, code)
				if not BattleGroups.refresh(repo, candidate, proposed):
					tx.rollback()
					continue
				tx.commit(["military_cohorts", "military_rosters", "military_events"])
				for side: String in BattleSystem.SIDES:
					for member: String in proposed[side]:
						var entry := Units.record(state, member)
						entry.clear()
						entry.merge(Units.record(candidate, member))
				battle.clear()
				battle.merge(proposed)
		state.conduct_marks[marker] = state.tick


## The realm a unit serves: its row's kingdom ("" for an unknown unit). The
## crown's regiments are the player realm's, the raider's the raider realm's.
static func realm_of(repo: DataRepository, code: String, state: GameState = null) -> String:
	return String(Units.row(repo, code, state).get("kingdom_code", ""))

## The training grade a hidden training value shows as: its mirrored cell (a message).
static func training_grade(repo: DataRepository, training: int) -> Variant:
	for g: Dictionary in repo.army_training_grades:
		if training > int(g["above"]):
			return DataRepository.authored(g, "label")
	if repo.army_training_grades.is_empty():
		return ""
	var lowest: Dictionary = repo.army_training_grades.back()
	return DataRepository.authored(lowest, "label")

## Strong, Average or Weak: the regiment's defending power over the mean of
## the player's regiments of the same kind (land or fleet). A kind of one is
## Average.
static func strength_grade(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var reg := Units.row(repo, code, state)
	if reg.is_empty():
		return Msg.ok()
	var naval := String(reg.get("is_naval", "0")) == "1"
	var sum := 0
	var n := 0
	for r: Dictionary in MapRegiments.regiments_of(repo, repo.resolve_realm("player_realm"), state):
		if (String(r.get("is_naval", "0")) == "1") != naval:
			continue
		sum += ArmyPower.power(repo, state, String(r["regiment_code"]), "defend")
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


## The two bars over a regiment on the map (红色是健康度 — 综合
## 战备, the readiness — 黄色是战略补给数), per mille: Vector2i(readiness,
## days in hand over the carried load, stores_permille — it falls every day). A
## regiment that is not the player's has no state, and reads as it would
## start (dev mode shows every realm's).
static func bars_of(repo: DataRepository, state: GameState, code: String) -> Vector2i:
	var reg := Units.row(repo, code, state)
	if reg.is_empty():
		return Vector2i.ZERO
	var st := Units.record_or_start(repo, state, code)
	if st.is_empty():
		st = starting_state(repo, reg)
	var use := ArmyStores.supply_use(repo, reg, state)
	var supply := ArmyStores.supply_score(repo, int(st["supplies"]), use)
	return Vector2i(readiness_permille(repo, supply, int(st["morale"]), int(st["training"])),
		ArmyStores.stores_permille(repo, int(st["supplies"]), use, ArmyStores.carry_of(repo, st)))


## --- Orders ---------------------------------------------

## STANDBY is a column under no order: at the campaign's start. GARRISON is the
## order to hold the ground: a march that ARRIVES garrisons where it stops,
## and ARMY_GARRISON —
## now only the route menu's Cancel march — halts a column into one 
## (a garrison stands behind the shield, the spear laid over it). The
## 3D piece plays one clip each.
const ORDER_STANDBY := "standby"
const ORDER_GARRISON := "garrison"
const ORDER_MARCH := "march"
## The battle stance (data/battle/battle_stances.csv) a regiment starts with and an
## old save's regiments read as; ARMY_STANCE changes it by courier.
const STANCE_DEFAULT := "steady"
