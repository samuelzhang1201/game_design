class_name ArmySeats
extends RefCounted
## Who holds a town's seat and who camps round a town. Read only: ArmyGround settles them.


## The seats in play: the campaign's, else — no state, or a state with no
## roster, as ArmySystem.roster reads it — the pack's opening ones.
static func _seats(repo: DataRepository, state: GameState) -> Dictionary:
	return state.town_seat if state != null and not state.army_roster.is_empty() else ArmySplit.seats_of(repo)


## Whether kingdom `k` holds `town` now (MapOwnership.town_holder): its occupier
## while it is occupied (a town taken by siege, either side's: its province does
## not move, yet the old holder's units hold no seat or camp by it until it is
## freed, and the occupier's do), else its province's owner.
static func holds(repo: DataRepository, state: GameState, k: String, town: String) -> bool:
	return repo.burgs.has(town) and MapOwnership.town_holder(repo, state, town) == k


## The unit holding `town`'s seat, "" for an empty one.
static func seat_of(repo: DataRepository, state: GameState, town: String) -> String:
	return String(_seats(repo, state).get(town, ""))


## The town whose seat `code` holds — one its own kingdom holds — else "".
## What earns the works and the garrison's morale. A unit holds one seat at
## most; were it ever on two, the earlier town code is the one.
static func seated_in(repo: DataRepository, state: GameState, code: String) -> String:
	if Units.is_foe(state, code) and state.foes[code].host != "":
		return ""   # a raised host's unit left its camp (EnemyAi.spawn); a host-less foe (a militia) may hold one
	var seats := _seats(repo, state)
	if seats.find_key(code) == null:
		return ""
	var found := ""
	for town: String in seats:
		if String(seats[town]) == code and (found == "" or town < found):
			found = town
	if found == "":
		return ""
	var reg := Units.row(repo, code, state)
	return found if reg != null and holds(repo, state, reg.kingdom_code, found) else ""


## The held town a STANDING land unit settled around (the town it camped by,
## `camp_town`), the seat's own town included; "" on the march, in the field,
## afloat, or round a town its kingdom no longer holds. What feeds it.
static func camped_by(repo: DataRepository, state: GameState, code: String) -> String:
	var reg := Units.row(repo, code, state)
	if reg == null or reg.is_naval or Units.is_foe(state, code):
		return ""
	var town := reg.camp_town
	if state != null and state.regiments.has(code):
		var entry: Regiment = state.regiments[code]
		if entry.order == ArmySystem.ORDER_MARCH:
			return ""
		town = entry.camp_town
	return town if town != "" and holds(repo, state, reg.kingdom_code, town) else ""
