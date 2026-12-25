class_name BattleMatchup
extends RefCounted
## Matchups against the arms actually faced.
##
## An arm's base power (ArmyPower.arm_base) is the mean of ALL its data/army/army_matchups.csv
## rows, whoever it fights. This factor puts the situation back: for each of a unit's arms, the
## people-weighted mean over the opposing units' arms of its row against that arm (the attack
## column when it attacks, defense when it defends; a pair with no row reads the column's mean),
## over that column's mean. The unit's factor is the people-weighted mean of its arms' ratios, so a
## foe of every arm alike gives 1000 in either stance and only the edge of the matchup is new.
## People = count x crew, in the pack's order of arms; a foe's people are weighted by its fit share.


## The factor row for `code` against `enemies` (unit codes), for a battle's factor list.
static func factor(repo: DataRepository, state: GameState, code: String, enemies: Array, attacking: bool) -> Dictionary:
	var foes: Array = []
	var fit: Array = []
	for enemy: Variant in enemies:
		var foe := Units.row(repo, String(enemy), state)
		foes.append(foe.arms() if foe != null else {})
		fit.append(ArmySystem.fit_permille(repo, state, String(enemy)))
	var own := Units.row(repo, code, state)
	return {"source": "matchup:arms", "category": "formation_terrain",
		"permille": permille(repo, own.arms() if own != null else {}, foes, attacking, fit),
		"reason": Msg.make("battle.reason.matchup")}


## `own` and each of `foes` are rows of arm -> count (a regiment row will do); `foe_fit[i]` is
## foe i's fit share in per-mille (missing = 1000).
static func permille(repo: DataRepository, own: Dictionary, foes: Array, attacking: bool,
		foe_fit: Array = []) -> int:
	var against: Dictionary = {}
	var foe_people := 0
	for arm in repo.arms:
		var people := 0
		for i: int in foes.size():
			var fit := int(foe_fit[i]) if i < foe_fit.size() else 1000
			people += _people(repo, foes[i] as Dictionary, arm) * maxi(0, fit)
		if people > 0:
			against[arm] = people
			foe_people += people
	var own_people := 0
	var weighted := 0
	for arm in repo.arms:
		var people := _people(repo, own, arm)
		if people <= 0 or foe_people <= 0:
			continue
		var stance := "attack" if attacking else "defend"
		var rows := of_arm(repo, arm)
		var column := 0
		for vs: String in rows:
			column += rows[vs].by(stance)
		@warning_ignore("integer_division")  # the column's whole mean
		var mean := column / rows.size() if not rows.is_empty() else 0
		var sum := 0
		for foe_arm: String in against:
			sum += int(against[foe_arm]) * (rows[foe_arm].by(stance) if rows.has(foe_arm) else mean)
		@warning_ignore("integer_division")  # whole per-mille: the foe-weighted value, then its ratio to the mean
		var ratio := sum / foe_people * 1000 / mean if mean > 0 else 1000
		weighted += people * ratio
		own_people += people
	@warning_ignore("integer_division")  # the unit's whole people-weighted mean
	return weighted / own_people if own_people > 0 else 1000


## What each arm it meets makes of `arm`'s fighting, in the file's order; none for an arm the table
## lacks.
static func of_arm(repo: DataRepository, arm: String) -> Dictionary[String, FightFactor]:
	var none: Dictionary[String, FightFactor] = {}
	return repo.army_matchups.get(arm, none)


static func _people(repo: DataRepository, row: Dictionary, arm: String) -> int:
	return maxi(0, int(float(row.get(arm, 0)))) * repo.arms[arm].crew
