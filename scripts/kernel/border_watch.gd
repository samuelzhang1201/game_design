class_name BorderWatch
extends RefCounted
## The Marshal's word that a wave of the enemy is in the realm: one letter a wave, on the first day the
## crown sees a unit of it on its own land (Sighting.seen_foes). A rumour says that men have crossed;
## this says that ours have seen them. It stops no clock and moves no value. The letter itself is the
## memory that a wave has been told of (MissiveLog keeps it apart), so nothing else is saved.

const KIND := "border_crossed"
## Each wave by the name its letter's fact carries: the roles of its hosts (EnemyAi).
const WAVES: Dictionary[String, String] = {"foray": EnemyAi.ROLE_RAIDER, "invasion": EnemyAi.INVASION}


## Once a day, after the hosts have moved and before the battles, so that the king hears of an enemy
## before his men fight him.
static func day(repo: DataRepository, state: GameState) -> void:
	var waiting := WAVES.keys().filter(func(wave: String) -> bool: return not __told(state, wave))
	if waiting.is_empty() or state.foes.is_empty():
		return
	for foe: String in Sighting.seen_foes(repo, state):
		var wave := __wave_of(repo, state, foe)
		if wave in waiting and __on_our_land(repo, state, state.foes[foe].at()):
			waiting.erase(wave)
			MissiveLog.add(repo, state, MissiveWriter.border_crossed(repo, state, wave, state.foes[foe].at()))


static func __told(state: GameState, wave: String) -> bool:
	return state.missives.any(func(m: Missive) -> bool: return m.kind == KIND and m.facts[0].key == wave)


static func __wave_of(repo: DataRepository, state: GameState, foe: String) -> String:
	for wave: String in WAVES:
		if state.foes[foe].host in EnemyAi.hosts_in(repo, state, WAVES[wave]):
			return wave
	return ""


static func __on_our_land(repo: DataRepository, state: GameState, at_m: Vector2i) -> bool:
	var cell := MapEconomy.cell_at(repo, ArmyRoute.metres_to_pack(repo, at_m))
	return cell >= 0 and MapOwnership.owner_of(repo, state, MapManors.province_of(repo, cell, state)) == repo.resolve_realm("player_realm")
