class_name RealmFeuds
extends RefCounted
## Which kingdoms are at war with each other on the road and in the field: the
## player's with the raider's, and any pair whose diplomacy row says Enemy. Made
## for one piece of work (a day's march, a merging of battles), since it keeps
## what it has answered.

var __player: String
var __raider: String
var __diplomacy: Dictionary
var __answered: Dictionary = {}   # "a|b" -> bool


func _init(repo: DataRepository) -> void:
	__player = repo.resolve_realm("player_realm")
	__raider = repo.resolve_realm("raider_realm")
	__diplomacy = repo.world_table("political", "diplomacy")


func at_war(a: String, b: String) -> bool:
	if a == b:
		return false
	var key := a + "|" + b
	if not __answered.has(key):
		__answered[key] = (a == __player and b == __raider) or (a == __raider and b == __player) \
			or __enemy_row(a, b) or __enemy_row(b, a)
	return bool(__answered[key])


func __enemy_row(from: String, to: String) -> bool:
	return String((__diplomacy.get("%s>%s" % [from, to], {}) as Dictionary).get("stance", "")) == "Enemy"
