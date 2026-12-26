extends RefCounted
## A field battle met on the march, for the tests and the tool that play whole ones
## (test_battle_field_sweep, tools/battle_sweep): two hosts set down a day's march apart on
## open ground, each ordered through the other, and the game's own days until their last battle is over.

const SuiteData := preload("res://tests/suite_data.gd")
const Play := preload("res://tests/invasion_play.gd")

const APART_M := 12000  ## from host to host as the day opens
const ABREAST_M := 3000  ## from unit to unit of a host
const LAST_DAY := 40  ## days played at most
const LAND_STEP_M := 6000


## A campaign on `seed_value` with `ours` units of the crown's and `theirs` of the raider's marching
## at each other, `riverside` beside water: `{state, ours, theirs}`, the codes of each.
static func meet(repo: DataRepository, seed_value: int, ours: int, theirs: int, riverside := false) -> Dictionary:
	var s := SuiteData.summoned(repo, SuiteData.campaign(repo, seed_value))
	var spot := ground(repo, riverside)
	Play.park_army(repo, s, spot)
	s.town_seat.clear()   # a unit that keeps its town's seat would fight in the field as if behind its walls (ArmyGround.seated_in)
	var foes: Array = []
	for host: RaidHost in repo.raid_hosts:
		for code: String in ArmySystem.host_units(repo, null, host):
			if not Units.is_naval(repo, code) and not code in foes:
				foes.append(code)
	foes.sort()
	foes = foes.slice(0, theirs)
	var mine: Array = Play.land_regiments(repo, 400).slice(0, ours)
	for i: int in foes.size():
		s.foes[foes[i]] = ArmySystem.starting_state(repo, Units.row(repo, foes[i], s), s)
		Regiment.edit_of(s, foes[i]).extra["battle_plan"] = "attack"
		__set_down(repo, s, foes[i], spot, 1, i, foes.size())
	for i: int in mine.size():
		__set_down(repo, s, mine[i], spot, -1, i, mine.size())
	return {"state": s, "ours": mine, "theirs": foes}


static func __set_down(repo: DataRepository, s: GameState, code: String, spot: Vector2i, side: int, index: int, count: int) -> void:
	@warning_ignore("integer_division")
	var from := spot + Vector2i(side * APART_M / 2, (index * 2 - count + 1) * ABREAST_M / 2)
	Play.place(repo, s, code, from, ArmySystem.ORDER_MARCH)
	var entry := Regiment.edit_of(s, code)
	entry.dest_x_m = spot.x - side * APART_M
	entry.dest_y_m = from.y
	entry.supplies = 400000


## The first ground of the pack with nothing in the way for a battle of two full sides, off every
## town; `riverside`, the first with open water in reach of it and a way across the front.
static func ground(repo: DataRepository, riverside := false) -> Vector2i:
	var grid := MarchPath.of_pack(repo)
	var home := Play.town_m(repo, repo.burgs.keys().filter(func(t: String) -> bool:
		return repo.burgs[t].kingdom_code == repo.resolve_realm("player_realm"))[0])
	for ring: int in range(2, 40):
		for step: int in ring * 8:
			var spot := home + Vector2i((Vector2.from_angle(TAU * step / (ring * 8)) * ring * LAND_STEP_M).round())
			if ArmyTerrain.town_at(repo, MapCoords.metres_to_pack(repo, spot)) == "" and __suits(grid, spot, riverside):
				return spot
	push_error("battle_field: no ground")
	return home


static func __suits(grid: MarchPath, spot: Vector2i, riverside: bool) -> bool:
	var wet := 0
	for x: int in range(-9000, 9001, 1500):
		for y: int in range(-9000, 9001, 1500):
			var at := spot + Vector2i(x, y)
			if grid.is_water(grid.cell_of(at)) or not grid.clear(at, at):
				wet += 1
				if not riverside or absi(y) < 2000:
					return false
	return wet >= 6 if riverside else true


## Plays the days until the hosts have met and their last battle is over, or LAST_DAY: `{contact, joined,
## end, why, winner, longest, rounds, ours_lost, theirs_lost}`: the days of the first contact, of the first fight between
## the lines and of the last end, counted from the first, -1 for what never came; the days and the rounds of the longest
## battle; the men each side lost.
static func play(repo: DataRepository, scene: Dictionary) -> Dictionary:
	var s: GameState = scene["state"]
	var engine := TickEngine.new(repo)
	var first := s.absolute_day()
	var opened := {}
	var out := {"contact": -1, "joined": -1, "end": -1, "why": "", "winner": "", "longest": 0, "rounds": 0,
		"ours_lost": 0, "theirs_lost": 0}
	while s.absolute_day() - first < LAST_DAY and (out["end"] < 0 or not s.battles.is_empty()):
		var today := s.absolute_day() - first
		var day := Play.day(engine, s, true)
		if day.status == "blocked":
			push_error("battle_field: the day waits on %s" % day.decision)
			break
		if day.status != "complete":
			push_error("battle_field: the day failed: %s" % day.error)
			break
		for event: Dictionary in day.journal.battles:
			__note(out, opened, scene, event, today)
	return out


static func __note(out: Dictionary, opened: Dictionary, scene: Dictionary, event: Dictionary, today: int) -> void:
	match String(event.get("kind", "")):
		"start":
			opened[int(event["battle_id"])] = today
			if out["contact"] < 0:
				out["contact"] = today
		"round":
			out["rounds"] = maxi(int(out["rounds"]), int(event["round"]))
			for pair: Dictionary in event["pairs"]:
				if pair["kind"] == "line" and out["joined"] < 0:
					out["joined"] = today
			for code: String in event["results"]:
				out["ours_lost" if code in scene["ours"] else "theirs_lost"] += int(event["results"][code]["dead"]) \
					+ int(event["results"][code]["wounded"])
		"end":
			out["end"] = today
			out["longest"] = maxi(int(out["longest"]), today - int(opened[int(event["battle_id"])]))
			out["why"] = String(event["why"])
			var held: Array = event.get(String(event["winner"]), [])
			out["winner"] = "" if held.is_empty() else ("ours" if held[0] in scene["ours"] else "theirs")
