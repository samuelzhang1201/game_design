class_name StagedField
extends RefCounted
## A field battle laid out for a picture (the opening's shots on the 3D map). It is made on a
## reign that no kernel holds, so no campaign is touched: units of the player's realm and of
## the raid hosts are put on open ground within contact of each other, each side on one spot,
## and the day's own rules (the contact scan, the battle's cells, the stand-off) draw them up.
## Nothing here places a unit in a line. Who stands on a field is `opening_fields.csv`; where
## it lies and how many days are run, `opening_field_*` (data/screens/opening/balance.csv).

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
	__draw_up(repo, reign, own + foe)
	return reign if not BattleSystem.battle_of(reign, own[0]).is_empty() else null


## The units `field` asks of `side`, in the order of its rows: for each row the first land
## units of its arm in code order that no earlier row took.
static func units_of(repo: DataRepository, reign: GameState, field: String, side: String) -> Array[String]:
	var pool: Array = (reign.regiments if side == OWN else reign.foes).keys().filter(func(c: String) -> bool:
		return not ArmyRoute.is_naval(repo, reign, c))
	pool.sort()
	var out: Array[String] = []
	for row: Dictionary in repo.opening_fields:
		if String(row["field"]) != field or String(row["side"]) != side:
			continue
		var left := int(row["units"])
		for code: String in pool:
			if left > 0 and code.ends_with("_" + String(row["arm"])) and not code in out:
				out.append(code)
				left -= 1
	return out


## Where the field lies: `{at, foe_at}`, where the player's units and the foe's are put, whole
## metres; {} when no ground serves. The grounds are tried camp by camp (the player's land
## units in code order), `opening_field_camp_km` from each on every one of WAYS, the foe
## `opening_field_foe_m` beyond; `opening_field_ground` passes over that many usable ones.
## `staged` are the player's units that go there, and `files` how many files abreast both
## lines need open.
static func ground_for(repo: DataRepository, reign: GameState, staged: Array[String], files: int) -> Dictionary:
	var camps: Array = reign.regiments.keys().filter(func(c: String) -> bool:
		return not ArmyRoute.is_naval(repo, reign, c))
	camps.sort()
	var skip := int(repo.bal("opening_field_ground"))
	for code: String in camps:
		for way: Vector2i in WAYS:
			var spot := Units.at_m(repo, reign, code) + way * int(repo.bal("opening_field_camp_km") * 1000.0)
			var beyond := spot + way * int(repo.bal("opening_field_foe_m"))
			if not __usable(repo, reign, spot, beyond, staged, camps, files):
				continue
			if skip > 0:
				skip -= 1
				continue
			return {"at": spot, "foe_at": beyond}
	return {}


## Whether a field at `spot`, the foe at `beyond`, is open dry ground with no town on it, far
## from every unit of the player's that is not `staged`, with `files` files open for both
## lines.
static func __usable(repo: DataRepository, reign: GameState, spot: Vector2i, beyond: Vector2i,
		staged: Array[String], camps: Array, files: int) -> bool:
	var grid := MarchPath.of_pack(repo)
	if grid != null and (not grid.clear(spot, beyond) or grid.is_water(grid.cell_of(spot))
			or grid.is_water(grid.cell_of(beyond))):
		return false
	for place: Vector2i in [spot, beyond]:
		if ArmyTerrain.town_at(repo, ArmyRoute.metres_to_pack(repo, place)) != "":
			return false
	var clear_m := int(repo.bal("opening_field_clear_km") * 1000.0)
	for other: String in camps:
		if not other in staged and Units.within(spot, Units.at_m(repo, reign, other), clear_m):
			return false
	var laid := BattleCells.ground(repo, beyond, spot, int(repo.bal("battle_standoff_gap_m")))
	return (laid["files"] as Array).size() >= files


## `codes` put at `at`, at a stand: one spot for a whole side, from which the battle's cells
## are one day's step off whichever file a unit is given. A unit of the player's leaves its
## camp for it, as one that marched there would have.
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


## Days run on `reign` until every unit of `codes` that is in a battle stands formed in its
## cell, `opening_field_days` at most. An encounter's notice is acknowledged as a run with
## nobody at the table would; any other decision ends the run where it stands.
static func __draw_up(repo: DataRepository, reign: GameState, codes: Array[String]) -> void:
	var engine := TickEngine.new(repo)
	for _day: int in int(repo.bal("opening_field_days")):
		var result := engine.resolve_day(reign)
		while String(result["status"]) == "blocked" and String(result["decision"].get("kind", "")) == "encounter":
			engine.resolve_decision(reign, String(result["decision"]["token"]), "continue")
			result = engine.resolve_day(reign)
		if String(result["status"]) != "complete" or formed(reign, codes):
			return


## Whether every unit of `codes` is in a battle and stands formed in its cell.
static func formed(reign: GameState, codes: Array[String]) -> bool:
	for code: String in codes:
		var battle := BattleSystem.battle_of(reign, code)
		if battle.is_empty() or not BattleDeployment.formed(battle, code):
			return false
	return true
