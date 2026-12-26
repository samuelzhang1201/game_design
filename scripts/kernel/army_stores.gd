class_name ArmyStores
extends RefCounted
## A regiment's supplies and morale: what it uses a month, what it eats a day,
## the days its stores last and the load it carries, and how hunger and
## stores move its morale. Static and pure;
## the month's settlement is ArmySystem.settle_month.

## Supplies a regiment uses in a month: living personnel weighted by identity
## (noble_quality.csv) times the per-head use and height tier of the cell it
## stands on NOW (position_of; the pack's own quarters when `state` is null —
## a campaign's opening stores, a regiment with no state)
## (data/army/army_height_supply.csv) — a fleet is not scaled. ONE rounding,
## at the end: two per-mille divisions in a row lost heads a first regiment's
## worth of supply to truncation twice.
static func supply_use(repo: DataRepository, reg: Unit, state: GameState = null) -> int:
	var supply_milli := ArmySystem.personnel_capacity(repo, reg) * 1000 if state == null else int(
		MilitaryQuality.profile(repo, state, reg.regiment_code)["supply_milli"])
	if state != null:
		supply_milli += PrisonerBurden.supply_milli(repo, state, reg.regiment_code)
	var per_head := int(repo.bal("army_supply_per_head_permille"))
	var terrain := ArmyTerrain.height_tier(repo, reg, state).supply_permille
	if supply_milli <= 0 or per_head <= 0 or terrain <= 0:
		return 0
	# One final rounding, with one grain unit as the minimum positive ration:
	# living remnants cannot become exempt from hunger through truncation.
	@warning_ignore("integer_division")
	return maxi(1, supply_milli * per_head * terrain / 1_000_000_000)

## The supplies a regiment eats on day `day` (1..DAYS_PER_TICK) of a month
## whose use is `use`: the month spread over its days in whole supplies, so
## the thirty days sum to exactly `use`.
static func day_bite(use: int, day: int) -> int:
	var n := Calendar.DAYS_PER_TICK
	var d := clampi(day, 1, n)
	@warning_ignore("integer_division")  # whole supplies, the month exact
	return use * d / n - use * (d - 1) / n


## One DAY of eating for every regiment of the player's realm, in code order
## (TickEngine, every day of the thirty, the tick's included): today's share of
## the month's use where it stands now.
static func eat_day(repo: DataRepository, state: GameState) -> void:
	ArmySystem.ensure(repo, state)
	var codes := state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null:
			continue
		eat_one(repo, state, reg, Regiment.edit_of(state, code))


## One regiment's meal of the day now running, written to its record `entry`, taken with
## Regiment.edit_of (a player's or a foe's — EnemyAi feeds its hosts through this): today's
## share (day_bite) of the month's use where it stands now, never below 0.
static func eat_one(repo: DataRepository, state: GameState, reg: Unit, entry: Regiment) -> void:
	entry.supplies = maxi(0, entry.supplies - day_bite(supply_use(repo, reg, state), state.day))


## The days in hand of a regiment with no one left to feed.
const NO_ONE_EATS := 999

## Whole days a regiment's `supplies` last at `use` a month: never saved,
## always read off the units.
static func days_in_hand(supplies: int, use: int) -> int:
	if use <= 0:
		return NO_ONE_EATS
	@warning_ignore("integer_division")  # whole days
	return maxi(supplies, 0) * Calendar.DAYS_PER_TICK / use

## The most units a regiment of `use` a month can carry: army_supply_max_days.
static func max_units(repo: DataRepository, use: int) -> int:
	@warning_ignore("integer_division")  # whole supplies
	return use * int(repo.bal("army_supply_max_days")) / Calendar.DAYS_PER_TICK

## A regiment's carried-load order, the default for no regiment.
static func carry_of(repo: DataRepository, entry: Regiment) -> int:
	return entry.carry_days if entry != null else int(repo.bal("army_carry_default_days"))

## The march's per-mille under a carried load (data/army/army_carry_loads.csv):
## the row with the most days not above `carry_days`; 1000 with no rows.
static func load_permille(repo: DataRepository, carry_days: int) -> int:
	var out := 1000
	for load in repo.army_carry_loads:
		if load.days <= carry_days:
			out = load.pace_permille
	return out

## The map's yellow bar: days in hand over the carried load, per mille,
## capped at 1000 — it falls a little every day the column eats.
static func stores_permille(_repo: DataRepository, supplies: int, use_per_month: int, carry_days: int) -> int:
	if use_per_month <= 0:
		return 1000
	var full := maxi(1, carry_days)
	@warning_ignore("integer_division")  # whole per-mille
	return clampi(maxi(supplies, 0) * Calendar.DAYS_PER_TICK * 1000 / (use_per_month * full), 0, 1000)

## A day of hunger for every land regiment of the player's realm, in code
## order: under army_supply_low_days days in hand morale falls
## army_morale_hungry_day, at none army_morale_starving_day instead.
static func hunger_day(repo: DataRepository, state: GameState) -> void:
	var codes := state.regiments.keys()
	codes.sort()
	for c in codes:
		var code := String(c)
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval:
			continue
		var use := supply_use(repo, reg, state)
		if use <= 0:
			continue   # it eats nothing: it never starves
		var supplies := state.regiments[code].supplies
		var loss := 0
		if supplies <= 0:
			loss = int(repo.bal("army_morale_starving_day"))
		elif days_in_hand(supplies, use) < int(repo.bal("army_supply_low_days")):
			loss = int(repo.bal("army_morale_hungry_day"))
		if loss > 0:
			var entry := Regiment.edit_of(state, code)
			entry.morale = maxi(0, entry.morale - loss)


## Where a regiment's morale is heading: from army_morale_starving with no
## stores to army_morale_fed with full ones, higher in garrison.
static func morale_mark(repo: DataRepository, score: int, garrison: bool) -> int:
	var lo := int(repo.bal("army_morale_starving"))
	var hi := int(repo.bal("army_morale_fed"))
	@warning_ignore("integer_division")
	var mark := lo + (hi - lo) * clampi(score, 0, 1000) / 1000
	if garrison:
		mark += int(repo.bal("army_morale_garrison_bonus"))
	return clampi(mark, 0, 100)

## One month's drift of morale toward its mark, never overshooting.
static func drift_morale(morale: int, mark: int, step: int) -> int:
	if morale < mark:
		return mini(morale + step, mark)
	return maxi(morale - step, mark)

## well_fed / short_rations / starving — the band a supply score falls in
## (data/army/army_morale_bands.csv, highest min_score first); a message
## names it as a `band` param, worded army.morale.<band>.
static func morale_band(repo: DataRepository, score: int) -> String:
	for one in repo.army_morale_bands:
		if score >= one.min_score:
			return one.band
	return ""


## Supplies as a score, per mille:
## full at army_supply_low_days days in hand or more, falling linearly to 0
## at none — only a hungry column is slowed and loses heart. A banner that
## uses nothing never runs short.
static func supply_score(repo: DataRepository, supplies: int, use_per_month: int) -> int:
	if use_per_month <= 0:
		return 1000
	var low := maxi(1, int(repo.bal("army_supply_low_days")))
	@warning_ignore("integer_division")  # whole per-mille
	return clampi(maxi(supplies, 0) * Calendar.DAYS_PER_TICK * 1000 / (use_per_month * low), 0, 1000)


## Any land regiment under army_supply_low_days days in hand (TriggerDsl
## host_hungry; the line hunger_day starts taking morale at).
static func any_hungry(repo: DataRepository, state: GameState) -> bool:
	var low := int(repo.bal("army_supply_low_days"))
	for code: String in state.regiments:
		var reg := Units.row(repo, code, state)
		if reg == null or reg.is_naval:
			continue
		if days_in_hand(state.regiments[code].supplies, supply_use(repo, reg, state)) < low:
			return true
	return false


## The hungriest live column of a host: its whole days in hand; -1 with none.
static func least_days(repo: DataRepository, state: GameState, host_code: String, after_meal := false) -> int:
	var least := -1
	for c: String in ArmySystem.live_regiments(repo, state, host_code):
		var use := supply_use(repo, Units.row(repo, c, state), state)
		var supplies: int = state.foes[c].supplies
		if after_meal:
			supplies = maxi(0, supplies - day_bite(use, state.day))
		var days := days_in_hand(supplies, use)
		least = days if least < 0 else mini(least, days)
	return least


## The mean morale of a host's live columns, whole points; 0 with none.
static func mean_morale(repo: DataRepository, state: GameState, host_code: String) -> int:
	var live := ArmySystem.live_regiments(repo, state, host_code)
	var sum := 0
	for c: String in live:
		sum += state.foes[c].morale
	@warning_ignore("integer_division")  # whole points
	return sum / maxi(1, live.size())
