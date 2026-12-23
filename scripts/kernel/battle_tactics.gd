class_name BattleTactics
extends RefCounted
## A unit's tactic in a field battle (data/battle/tactics.csv) and what beats what
## (tactic_matchups.csv): what a pair of tactics makes of two units' strength, the tactic a
## commander picks of himself, and how far his hint of the foe's is to be trusted. Pure
## arithmetic on the tables; it draws no dice and reads no state.

const FOOT := "foot"
const HORSE := "horse"
const ARCHERS := "archers"


## The tactics of an arm in the order they are offered; [] for guns, which have none. Without an
## `open_side` on the foe's line, those that need one are left out.
static func of_arm(repo: DataRepository, arm: String, open_side := true) -> Array[String]:
	var out: Array[String] = []
	for tactic: String in repo.battle_tactics:
		var row: Dictionary = repo.battle_tactics[tactic]
		if row["arm"] == arm and (open_side or not row["needs_open_side"]):
			out.append(tactic)
	return out


## Per mille of its power a unit under `own` fights at against one under `foe`: its attack, changed
## by what it meets, by its defence. "" is a unit with no tactic, 1000. `acting` is false for horse
## on a day they do not ride (no side open, or regrouping): they stand in their cell at 1000.
static func strength_permille(repo: DataRepository, own: String, foe: String, acting := true) -> int:
	if own == "" or not acting:
		return 1000
	var row: Dictionary = repo.battle_tactics[own]
	var against := int((repo.battle_tactic_matchups.get(own, {}) as Dictionary).get(foe, 1000))
	@warning_ignore("integer_division")
	return int(row["attack_permille"]) * against * int(row["defence_permille"]) / 1000000


## The tactics that `own` clearly beats (`strong`) and clearly loses to (`weak`) between even units:
## those its odds stand at least `battle_tactic_edge_permille` above or below even against.
static func edges(repo: DataRepository, own: String) -> Dictionary:
	var out := {"strong": [], "weak": []}
	var edge := int(repo.bal("battle_tactic_edge_permille"))
	for foe: String in repo.battle_tactics:
		var odds := BattleRounds.odds_permille(strength_permille(repo, own, foe), strength_permille(repo, foe, own))
		if odds >= 500 + edge:
			out["strong"].append(foe)
		elif odds <= 500 - edge:
			out["weak"].append(foe)
	return out


## Per mille of its strength a unit under `own` keeps while another strikes its flank or rear.
static func flanked_permille(repo: DataRepository, own: String) -> int:
	return int(repo.bal("battle_flanked_permille")) if own == "" else int(repo.battle_tactics[own]["flanked_permille"])


## Whether a unit under `tactic` acts on it on `today`. Only horse ever wait: for the `ready_day` they
## may ride again (BattleCharge.ready_day), and for an `open_side` where the tactic needs one.
static func acts(repo: DataRepository, tactic: String, open_side: bool, ready_day: int, today: int) -> bool:
	if tactic == "":
		return false
	var row: Dictionary = repo.battle_tactics[tactic]
	return row["arm"] != HORSE or ((open_side or not row["needs_open_side"]) and today >= ready_day)


## The first day a unit may ride again that rode under `tactic` on `day`.
static func ready_after(repo: DataRepository, tactic: String, day: int) -> int:
	return day + 1 + int(repo.battle_tactics[tactic]["rest_days"])


## The tactic a commander picks of himself among those `offered`, "" for none: the best odds on
## average over all that the `foe_arms` he faces might do, moved by his `boldness` and by his unit's
## `stance` (attack or hold). Equal ones go to the first offered.
static func choose(repo: DataRepository, offered: Array[String], foe_arms: Array[String], boldness: int, stance: String) -> String:
	var best := ""
	var best_score := 0
	for tactic: String in offered:
		var row: Dictionary = repo.battle_tactics[tactic]
		var score := __mean_odds(repo, tactic, foe_arms) + (boldness - 50) * int(row["bold_lean"])
		if row["stance"] == stance:
			score += int(repo.bal("battle_tactic_stance_permille"))
		if best == "" or score > best_score:
			best = tactic
			best_score = score
	return best


## `tactic`'s odds, per mille, over every tactic of every one of `foe_arms`; even against none.
static func __mean_odds(repo: DataRepository, tactic: String, foe_arms: Array[String]) -> int:
	var sum := 0
	var count := 0
	for arm: String in foe_arms:
		for foe: String in of_arm(repo, arm):
			sum += BattleRounds.odds_permille(strength_permille(repo, tactic, foe), strength_permille(repo, foe, tactic))
			count += 1
	@warning_ignore("integer_division")
	return sum / count if count > 0 else 500


## Per mille at which a commander of `martial` skill is right about the foe's tactic; `spied`: the
## crown's spies know that foe.
static func hint_permille(repo: DataRepository, martial: int, spied: bool) -> int:
	var chance := int(repo.bal("battle_hint_permille")) + (martial - 50) * int(repo.bal("battle_hint_martial_permille"))
	if spied:
		chance += int(repo.bal("battle_hint_spied_permille"))
	return clampi(chance, int(repo.bal("battle_hint_least_permille")), int(repo.bal("battle_hint_most_permille")))


## How sure he sounds: 0 he guesses, 1 he thinks so, 2 he would swear to it. His skill alone says
## so, never whether he is right.
static func hint_sureness(repo: DataRepository, martial: int) -> int:
	if martial < int(repo.bal("battle_hint_unsure_martial")):
		return 0
	return 2 if martial >= int(repo.bal("battle_hint_sure_martial")) else 1


## The tactic he names: the `truth` when `right`, else the `pick`-th (any whole number) of the
## others that arm could really use. The truth when it has no other.
static func hinted(repo: DataRepository, truth: String, open_side: bool, right: bool, pick: int) -> String:
	var others := of_arm(repo, String(repo.battle_tactics[truth]["arm"]), open_side)
	others.erase(truth)
	return truth if right or others.is_empty() else others[posmod(pick, others.size())]
