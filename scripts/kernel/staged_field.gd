class_name StagedField
extends RefCounted
## A field battle laid out for a picture (the opening's shots on the 3D map). It is made on a
## reign that no kernel holds, so no campaign is touched: units of the player's realm and of
## the raid hosts are put on open ground, a battle is begun between them as a contact begins
## one (BattleContacts.start_battle, join), and every unit is stood formed in the cell the
## battle gave it, the two lines `staged_field_gap_m` apart (BattleDeployment.stand_formed).
## No day is run: nobody has marched, closed or struck. Who stands on a field is
## `staged_fields.csv`; where it lies, `staged_field_*` (data/battle/balance.csv).

const OWN := "own"
const FOE := "foe"
## The ways a field may lie from a camp, in the order they are tried: east, west, south, north.
const WAYS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]


## `reign` with the units of `field` drawn up against each other, or null when the pack has no
## such units, no ground for them, or no battle came of it. `reign` is written: hand in a
## campaign that no kernel holds.
static func lay(repo: DataRepository, reign: GameState, field: String) -> GameState:
	if reign == null:
		return null
	for host: Dictionary in repo.raid_hosts:
		if not reign.ai_hosts.has(String(host["host_code"])):
			EnemyAi.spawn(repo, reign, host)
	var own := units_of(repo, reign, field, OWN)
	var foe := units_of(repo, reign, field, FOE)
	if own.is_empty() or foe.is_empty():
		return null
	var ground := ground_for(repo, reign, own, mini(maxi(own.size(), foe.size()), BattleCells.FILES.size()))
	if ground.is_empty():
		return null
	__stand(repo, reign, own, ground["at"])
	__stand(repo, reign, foe, ground["foe_at"])
	return reign if __draw_up(repo, reign, own, foe) else null


## The units `field` asks of `side`, in the order of its rows: for each row the first land
## units of its arm in code order that no earlier row took.
static func units_of(repo: DataRepository, reign: GameState, field: String, side: String) -> Array[String]:
	var pool: Array = (reign.regiments if side == OWN else reign.foes).keys().filter(func(c: String) -> bool:
		return not ArmyRoute.is_naval(repo, reign, c))
	pool.sort()
	var out: Array[String] = []
	for row: Dictionary in repo.staged_fields:
		if String(row["field"]) != field or String(row["side"]) != side:
			continue
		var left := int(row["units"])
		for code: String in pool:
			if left > 0 and code.ends_with("_" + String(row["arm"])) and not code in out:
				out.append(code)
				left -= 1
	return out


## Where the field lies: `{at, foe_at}`, where the player's units and the foe's are put, whole
## metres; {} when no ground serves: the one of `grounds` that `staged_field_ground` counts
## to, from 0.
static func ground_for(repo: DataRepository, reign: GameState, staged: Array[String], files: int) -> Dictionary:
	var all := grounds(repo, reign, staged, files)
	var pick := int(repo.bal("staged_field_ground"))
	return all[pick] if pick >= 0 and pick < all.size() else {}


## Every ground a field may lie on, `{at, foe_at}` each, in the order they are found: camp
## by camp (the player's land units in code order), `staged_field_camp_km` from each on
## every one of WAYS, the foe a cell and `staged_field_gap_m` beyond (the middles of the
## two lines). `staged` are the player's units that go there, and `files` how many files
## abreast both lines need open.
static func grounds(repo: DataRepository, reign: GameState, staged: Array[String], files: int) -> Array[Dictionary]:
	var camps: Array = reign.regiments.keys().filter(func(c: String) -> bool:
		return not ArmyRoute.is_naval(repo, reign, c))
	camps.sort()
	var out: Array[Dictionary] = []
	for code: String in camps:
		for way: Vector2i in WAYS:
			var spot := Units.at_m(repo, reign, code) + way * int(repo.bal("staged_field_camp_km") * 1000.0)
			var beyond := spot + way * (BattleCells.cell_m(repo) + int(repo.bal("staged_field_gap_m")))
			if __usable(repo, reign, spot, beyond, staged, camps, files):
				out.append({"at": spot, "foe_at": beyond})
	return out


## How far the ground rises or falls under a field, whole metres, as the kernel knows height
## (the pack's cells): the highest less the lowest of the two lines' middles and the ends of
## `files` files to either hand of each.
static func rise_m(repo: DataRepository, spot: Vector2i, beyond: Vector2i, files: int) -> int:
	var way := Vector2(beyond - spot).normalized()
	@warning_ignore("integer_division")
	var hand := Vector2i((Vector2(-way.y, way.x) * float(BattleCells.pitch_m(repo) * (files / 2))).round())
	var low := 1 << 30
	var high := -(1 << 30)
	for middle: Vector2i in [spot, beyond]:
		for at: Vector2i in [middle - hand, middle, middle + hand]:
			var h := Elevation.metres_of_cell(repo, MapEconomy.cell_at(repo, ArmyRoute.metres_to_pack(repo, at)))
			low = mini(low, h)
			high = maxi(high, h)
	return high - low


## Whether a field at `spot`, the foe at `beyond`, is open dry ground with no town or village
## by it, far from every unit of the player's that is not `staged`, with `files` files open
## for both lines, and level: it rises no more than `staged_field_level_m` under them (rise_m).
static func __usable(repo: DataRepository, reign: GameState, spot: Vector2i, beyond: Vector2i,
		staged: Array[String], camps: Array, files: int) -> bool:
	var grid := MarchPath.of_pack(repo)
	if grid != null and (not grid.clear(spot, beyond) or grid.is_water(grid.cell_of(spot))
			or grid.is_water(grid.cell_of(beyond))):
		return false
	if __settled(repo, spot, beyond):
		return false
	var clear_m := int(repo.bal("staged_field_clear_km") * 1000.0)
	for other: String in camps:
		if not other in staged and __by_the_way(Units.at_m(repo, reign, other), spot, beyond, clear_m):
			return false
	if rise_m(repo, spot, beyond, files) > int(repo.bal("staged_field_level_m")):
		return false
	var laid := BattleCells.ground(repo, beyond, spot, int(repo.bal("staged_field_gap_m")))
	return (laid["files"] as Array).size() >= files


## Whether a town or village stands within `staged_field_burg_km` of the straight way from
## `spot` to `beyond`: its houses would stand between the lines or beside them.
static func __settled(repo: DataRepository, spot: Vector2i, beyond: Vector2i) -> bool:
	var reach := int(repo.bal("staged_field_burg_km") * 1000.0)
	for code: String in repo.burgs:
		var burg: Dictionary = repo.burgs[code]
		if __by_the_way(ArmyRoute.pack_to_metres(repo, Vector2(float(burg["x"]), float(burg["y"]))), spot, beyond, reach):
			return true
	return false


## Whether `point` lies within `metres` of the straight way from `spot` to `beyond`, which
## runs along one of WAYS: whole metres, the nearest point of the way found by its two ends.
static func __by_the_way(point: Vector2i, spot: Vector2i, beyond: Vector2i, metres: int) -> bool:
	var nearest := Vector2i(clampi(point.x, mini(spot.x, beyond.x), maxi(spot.x, beyond.x)),
		clampi(point.y, mini(spot.y, beyond.y), maxi(spot.y, beyond.y)))
	return Units.within(point, nearest, metres)


## `codes` put at `at`, at a stand: one spot for a whole side, the middle of the line it
## will stand in. A unit of the player's leaves its camp for it, as one that marched there
## would have.
static func __stand(repo: DataRepository, reign: GameState, codes: Array[String], at: Vector2i) -> void:
	for code: String in codes:
		if reign.regiments.has(code):
			ArmyGround.leave(repo, reign, code)
		var entry := Units.record(reign, code)
		entry["x_m"] = at.x
		entry["y_m"] = at.y
		entry["dest_x_m"] = at.x
		entry["dest_y_m"] = at.y
		entry["order"] = ArmySystem.ORDER_STANDBY


## The battle between `own` and `foe`, begun as a contact begins one, and every unit of it
## stood formed in its cell. False when the kernel begins no battle there, or a unit could
## not join it.
static func __draw_up(repo: DataRepository, reign: GameState, own: Array[String], foe: Array[String]) -> bool:
	if not BattleContacts.start_battle(repo, reign, own[0], foe[0], "", []):
		return false
	var battle := BattleSystem.battle_of(reign, own[0])
	for side: Array[String] in [own, foe]:
		for code: String in side.slice(1):
			if not BattleContacts.join(repo, reign, int(battle["id"]), code, BattleRules.side_of(battle, side[0])):
				return false
	BattleDeployment.stand_formed(repo, reign, battle, int(repo.bal("staged_field_gap_m")))
	return formed(reign, own + foe)


## Whether every unit of `codes` is in a battle and stands formed in its cell.
static func formed(reign: GameState, codes: Array[String]) -> bool:
	for code: String in codes:
		var battle := BattleSystem.battle_of(reign, code)
		if battle.is_empty() or not BattleDeployment.formed(battle, code):
			return false
	return true
