class_name MilitaryPopulation
extends RefCounted
## Residents include serving and captive people. Only death reduces residents;
## enlistment reserves them and release makes them available without adding people.
const FIELDS: Array[String] = ["rural_population", "urban_population"]

static func occupied(state: GameState, province: String, field := "") -> int:
	var total := 0
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.source_province != province:
			continue
		if field != "" and cohort.source_population_field != field:
			continue
		total += cohort.held()
	return total

## Promises reserve released civilians at their original population source.
static func restricted(state: GameState, province: String, field := "") -> int:
	var total := 0
	for cohort: MilitaryCohort in state.military_cohorts.values():
		if cohort.source_province != province:
			continue
		if field != "" and cohort.source_population_field != field:
			continue
		for promise: Dictionary in cohort.civilian_promises:
			if promise_active(state, promise):
				total += int(promise["count"])
	return total

## Msg.ok(), or why `person` may not serve: a live promise not to fight
## (order.refused.commander_promised[_until]), its saved reason nested.
static func service_refusal(state: GameState, person: String) -> Dictionary:
	if person.is_empty():
		return Msg.ok()
	# The person's first cohort by id that holds a live promise answers. UnitGait asks
	# this of every marching unit's commander twice a tactical substep, so the person's
	# cohorts come from MilitaryIndex, not from a scan of the whole ledger.
	var first := ""
	var refusal := Msg.ok()
	for id: String in MilitaryIndex.cohorts_of(state, person):
		var cohort: MilitaryCohort = state.military_cohorts[id]
		if first != "" and id > first:
			continue
		for promise: Dictionary in cohort.civilian_promises:
			if not promise_active(state, promise):
				continue
			var until_day := int(promise["until_day"])
			# the promise's reason is saved history (a sentence until I18N step 19)
			var why: Variant = promise["reason"]
			var said: Dictionary = why if Msg.is_message(why) else Msg.legacy(String(why))
			first = id
			refusal = Msg.make("order.refused.commander_promised", {"reason": said}) if until_day == 0 \
				else Msg.make("order.refused.commander_promised_until", {"reason": said, "day": until_day})
			break
	return refusal

static func promise_active(state: GameState, promise: Dictionary) -> bool:
	var until_day := int(promise["until_day"])
	return int(promise["count"]) > 0 and (until_day == 0 or until_day >= state.absolute_day())

static func available(repo: DataRepository, state: GameState, province: String, field := "") -> int:
	if bool(state.military_migration.get("recruitment_blocked", false)):
		return 0
	if field == "":
		var total := 0
		for source_field: String in FIELDS:
			total += available(repo, state, province, source_field)
		return total
	if not field in FIELDS:
		return 0
	var people: Variant = WorldLedger.value_of(repo, state, path(province, field))
	if people == null:
		return 0
	@warning_ignore("integer_division")
	var eligible := int(people) * clampi(int(repo.bal("recruitment_eligible_permille")), 0, 1000) / 1000
	return maxi(0, eligible - occupied(state, province, field) - restricted(state, province, field))

static func path(province: String, field: String) -> String:
	return "economy.provinces.%s.%s" % [province, field]
