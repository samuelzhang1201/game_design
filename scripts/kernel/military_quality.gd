class_name MilitaryQuality
extends RefCounted

## Identity advantages come only from active, fit people. The wounded still
## draw food and wages; captives, dead and released personnel draw neither.
static func profile(repo: DataRepository, state: GameState, code: String) -> Dictionary:
	var fit := {"commoner": 0, "noble": 0}
	var wounded := {"commoner": 0, "noble": 0}
	if state != null:
		for id: String in UnitRoster.cohort_ids_of(state, code):
			var cohort: MilitaryCohort = state.military_cohorts.get(id)
			if cohort == null or cohort.stage != "active" or cohort.unit_code != code or not fit.has(cohort.identity):
				continue
			fit[cohort.identity] += cohort.fit
			wounded[cohort.identity] += cohort.wounded
	return from_counts(repo, int(fit["commoner"]), int(fit["noble"]), int(wounded["commoner"]), int(wounded["noble"]))

## Pure recruitment preview and the same arithmetic used by live rosters.
static func from_counts(repo: DataRepository, commoner_fit: int, noble_fit: int,
		commoner_wounded: int = 0, noble_wounded: int = 0) -> Dictionary:
	var fit := {"commoner": commoner_fit, "noble": noble_fit}
	var living := {"commoner": commoner_fit + commoner_wounded, "noble": noble_fit + noble_wounded}
	var power_milli := 0
	var discipline_milli := 0
	var supply_milli := 0
	var wage_milli := 0
	var breakdown: Array = []
	for identity: String in ["commoner", "noble"]:
		var row: Dictionary = repo.noble_quality[identity]
		var power := int(fit[identity]) * int(row["power_permille"])
		var discipline := int(fit[identity]) * int(row["discipline_permille"])
		var supply := int(living[identity]) * int(row["supply_permille"])
		var wage := int(living[identity]) * int(row["wage_per_1000_per_month"])
		power_milli += power
		discipline_milli += discipline
		supply_milli += supply
		wage_milli += wage
		breakdown.append({"identity": identity, "fit": int(fit[identity]), "living": int(living[identity]),
			"power_milli": power, "discipline_milli": discipline, "supply_milli": supply, "wage_milli": wage,
			"reason": Msg.diag("military_quality.breakdown", {"identity": identity})})
	var total_fit := commoner_fit + noble_fit
	@warning_ignore("integer_division")
	var power_permille := power_milli / total_fit if total_fit > 0 else 0
	@warning_ignore("integer_division")
	var discipline_permille := discipline_milli / total_fit if total_fit > 0 else 0
	@warning_ignore("integer_division")
	var monthly_wages := wage_milli / 1000
	return {"fit_by_identity": fit, "living_by_identity": living, "fit": total_fit,
		"living": int(living["commoner"]) + int(living["noble"]), "power_permille": power_permille,
		"discipline_permille": discipline_permille, "supply_milli": supply_milli,
		"wage_milli": wage_milli, "monthly_wages": monthly_wages, "breakdown": breakdown}
