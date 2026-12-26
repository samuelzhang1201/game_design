class_name MapManors
extends RefCounted
## Manors as units (MANOR_SYSTEM.md): the land cells of
## the pack, each with a name (political/manors.csv), a province, a HOUSE
## that holds it, a share of its province's people, buildings, rent, and a
## price. Kernel-pure and static, like MapOwnership, which it mirrors:
##
## - The owner is a family name. "The crown" is the player's family
##   (GameState.player_setup.family_name). A manor nobody has moved belongs
##   to its province's house (MapManors.house_name_of), so the pack needs no
##   manor-owner table and a re-export changes nothing.
## - GameState.manor_owner holds ONLY manors that moved, as province_owner
##   does; set_owner needs a reason and writes manor_log.
## - Population is never stored, and is WHOLE: a
##   province's country folk are apportioned to its manors by area x land
##   value and its townsfolk to its burgs' cells, by largest remainder — so
##   the manors of a province always sum EXACTLY to the province, and a
##   ledger move on the province moves every manor in it.
## - Every number in a formula is balance.csv (manor_*) or
##   manor_buildings.csv.


## How the crown may buy a manor (`purchase_of`), or why it may not.
class Purchase:
	extends Answer

	## "own", "domestic" or "foreign"; "" where it may not be bought.
	var kind := ""
	## The province it lies in, or for one abroad the province it would join.
	var province := ""


	static func of(p_kind: String, p_province: String) -> Purchase:
		var purchase := Purchase.new()
		purchase.kind = p_kind
		purchase.province = p_province
		return purchase


	static func none(why: Dictionary) -> Purchase:
		var purchase := Purchase.new()
		purchase.error = why
		return purchase


## One of the state's map_manors caches (a throwaway one with no state).
static func _state_cache(state: GameState, name: String) -> Dictionary:
	var bucket := StateCache.of(state, &"map_manors")
	if not bucket.has(name):
		bucket[name] = {}
	return bucket[name]

## The geometry that never changes (the manors of each province, each cell's weight), kept on the
## repository. What depends on a state (annexations, a house's manors, a province's people) is
## kept on the state, under the same name and keyed by what it reads.
static func repo_cache(repo: DataRepository) -> Dictionary:
	var kept := repo.derived_cache.bucket(&"map_manors")
	if kept.is_empty():
		kept.merge({"by_province": {}, "weight": {}, "area": {}})
	return kept

# ---- identity ---------------------------------------------------------------

static func is_manor(repo: DataRepository, cell_id: int) -> bool:
	return repo.manors.has(cell_id)

static func label_of(repo: DataRepository, cell_id: int) -> String:
	return repo.manors[cell_id].label if repo.manors.has(cell_id) else "Manor %d" % cell_id

static func code_of(repo: DataRepository, cell_id: int) -> String:
	return repo.manor(cell_id).manor_code

## The province a manor lies in NOW: the campaign's annexation when the
## crown bought it across the border (GameState.manor_province),
## else the pack's. A null state reads the pack alone, which is
## right for geometry that never moves (neighbours, shades).
static func province_of(repo: DataRepository, cell_id: int, state: GameState = null) -> String:
	if state != null and state.manor_province.has(str(cell_id)):
		return String(state.manor_province[str(cell_id)])
	return repo.manor(cell_id).province_code

static func burg_of(repo: DataRepository, cell_id: int) -> String:
	return repo.manor(cell_id).burg_code

## The manor a player or the model named: its code, else its label in any
## case, with or without a trailing "manor". -1 for none.
static func find(repo: DataRepository, text: String) -> int:
	var t := text.strip_edges()
	if t == "":
		return -1
	if t.is_valid_int() and repo.manors.has(int(t)):
		return int(t)
	if repo.manor_by_code.has(t):
		return int(repo.manor_by_code[t])
	var lower := t.to_lower()
	if repo.manor_by_label.has(lower):
		return int(repo.manor_by_label[lower])
	for suffix in [" manor", " Manor"]:
		if lower.ends_with(suffix.to_lower()):
			var bare := lower.substr(0, lower.length() - suffix.length())
			if repo.manor_by_label.has(bare):
				return int(repo.manor_by_label[bare])
			if repo.manor_by_label.has(bare + " manor"):
				return int(repo.manor_by_label[bare + " manor"])
	if repo.manor_by_label.has(lower + " manor"):
		return int(repo.manor_by_label[lower + " manor"])
	return -1

## The manors (cell ids, ascending) of a province — with a state, as they
## stand after any annexation (manors moved out gone, manors moved in added).
static func manors_of_province(repo: DataRepository, province_code: String, state: GameState = null) -> Array:
	var base := _pack_manors_of_province(repo, province_code)
	if state == null or state.manor_province.is_empty():
		return base
	var key := hash([repo.get_instance_id(), state.manor_province.hash(), province_code])
	var cache := _state_cache(state, "annex")
	if cache.has(key):
		return cache[key]
	if cache.size() > 4096:
		cache.clear()
	var moved: Dictionary = state.manor_province
	var out: Array = []
	for id: int in base:
		if not moved.has(str(id)):
			out.append(id)
	for k: String in moved:
		if String(moved[k]) == province_code and not out.has(int(k)):
			out.append(int(k))
	out.sort()
	cache[key] = out
	return out

static func _pack_manors_of_province(repo: DataRepository, province_code: String) -> Array:
	var c := repo_cache(repo)
	if (c["by_province"] as Dictionary).is_empty():
		var ids: Array = repo.manors.keys()
		ids.sort()
		for id: int in ids:
			var p := province_of(repo, id)
			if not c["by_province"].has(p):
				c["by_province"][p] = []
			(c["by_province"][p] as Array).append(id)
	return (c["by_province"] as Dictionary).get(province_code, [])

# ---- shades: neighbouring provinces told apart ------------------------------

## Provinces that touch: province code -> Array of province codes, from the
## cells' neighbour lists (two land cells of different provinces sharing an
## edge). Geometry, cached per repo.
static func province_neighbours(repo: DataRepository) -> Dictionary:
	var c := repo_cache(repo)
	if not c.has("neighbours"):
		var out: Dictionary = {}
		for id: int in repo.manors:
			var mine := province_of(repo, id)
			if mine == "":
				continue
			for n: int in ((repo.cells.get(id, {}) as Dictionary).get("neighbor_ids", PackedInt32Array()) as PackedInt32Array):
				var other := province_of(repo, n)
				if other == "" or other == mine:
					continue
				if not out.has(mine):
					out[mine] = []
				if not (out[mine] as Array).has(other):
					(out[mine] as Array).append(other)
		c["neighbours"] = out
	return c["neighbours"]

## A shade level per province, 0..levels-1, such that no two provinces that
## touch share one (neighbouring provinces' manors must
## not look alike, even under one house or one realm). Greedy over the
## provinces in code order — deterministic, and a planar map rarely needs
## more than a handful of levels. Cached per repo.
static func province_shades(repo: DataRepository, levels: int) -> Dictionary:
	var c := repo_cache(repo)
	var key := "shades_%d" % levels
	if not c.has(key):
		var adjacent := province_neighbours(repo)
		var codes: Array = repo.provinces.keys()
		codes.sort()
		var shades: Dictionary = {}
		for code: String in codes:
			var taken: Dictionary = {}
			for other: String in adjacent.get(code, []):
				if shades.has(other):
					taken[int(shades[other])] = true
			var level := 0
			while taken.has(level) and level < maxi(levels, 1) - 1:
				level += 1
			shades[code] = level
		c[key] = shades
	return c[key]

# ---- ownership --------------------------------------------------------------

## The player's family: the crown. The player character's LIVE family name
## (character creation may have renamed the house), else the setup's.
static func crown(state: GameState) -> String:
	if state == null:
		return ""
	var you: Character = state.characters.get("you", null)
	if you != null and you.family_name.strip_edges() != "":
		return you.family_name.strip_edges()
	return String(state.player_setup.get("family_name", "")).strip_edges()

## The house a manor belongs to when nobody has moved it: its province's —
## and when that is the royal house under the name it had before character
## creation renamed it (player_setup.house_was), it is the crown's.
static func default_owner(repo: DataRepository, state: GameState, cell_id: int) -> String:
	return province_house(repo, state, province_of(repo, cell_id, state))

## The house of a province when nobody has moved its manors: the province's
## own house, the crown's when it is the royal house under its old name.
static func province_house(repo: DataRepository, state: GameState, province: String) -> String:
	if province == "":
		return ""
	var house := house_name_of(repo, province)
	if state != null and house != "" and house == String(state.player_setup.get("house_was", "")):
		return crown(state)
	return house

static func owner_of(repo: DataRepository, state: GameState, cell_id: int) -> String:
	if state != null and state.manor_owner.has(str(cell_id)):
		return String(state.manor_owner[str(cell_id)])
	return default_owner(repo, state, cell_id)

static func is_crowns(repo: DataRepository, state: GameState, cell_id: int) -> bool:
	var c := crown(state)
	return c != "" and owner_of(repo, state, cell_id) == c

## A house the game knows: the crown, a bound family, a character's family,
## or a province's default house.
static func is_known_house(repo: DataRepository, state: GameState, family: String) -> bool:
	if family == "":
		return false
	if family == crown(state):
		return true
	for province: String in repo.house_bindings:
		if String(repo.house_bindings[province]) == family:
			return true
	for id in state.characters:
		if (state.characters[id] as Character).family_name == family:
			return true
	for province: String in repo.provinces:
		if house_name_of(repo, province) == family:
			return true
	return false

## Whether `reason` says nothing: an empty or blank sentence, or Msg.ok(). A
## manor never moves without a reason (invariant 4); the kernel's own reasons
## are messages (manor.reason.*).
static func no_reason(reason: Variant) -> bool:
	return Msg.is_ok(reason) if reason is Dictionary else String(reason).strip_edges() == ""


## Move a manor to a house. Refuses an unknown manor, an unknown house, a
## move to its present holder, and an empty reason — a manor that changed
## hands must be able to say why. Logs it as ChangeLog.OWNER.
static func set_owner(repo: DataRepository, state: GameState, cell_id: int, family: String,
		reason: Variant) -> bool:
	if not is_manor(repo, cell_id) or no_reason(reason):
		return false
	if not is_known_house(repo, state, family):
		return false
	var from := owner_of(repo, state, cell_id)
	if from == family:
		return false
	state.manor_owner[str(cell_id)] = family
	ChangeLog.add(state.manor_log, Change.Entry.of(state.tick, str(cell_id), ChangeLog.OWNER, reason).between(from, family))
	# a war workshop's rate is the crown's order: it does not pass with the land
	if family != crown(state):
		WorkshopSystem.forget(state, cell_id)
	return true

## Who CONTROLS a province: the house holding the most
## of its manors; a tie goes to the province's own house (the crown's, if
## that is the royal house), else to the first by name. The crown starts
## with the capital's province and gains or loses others manor by manor.
## Kept on the state per manor ownership (a reader asks it for every regiment
## or town, and a count walks the province's manors).
static func controller_of(repo: DataRepository, state: GameState, province_code: String) -> String:
	if state == null:
		return controller_among(repo, state, province_code, holdings_of_province(repo, state, province_code))
	var sig := hash([repo.get_instance_id(), repo.manors.size(), state.manor_owner.hash(),
		state.manor_province.hash(), crown(state), String(state.player_setup.get("house_was", ""))])
	var kept := _state_cache(state, "controller")
	if int(kept.get("sig", 0)) != sig or not kept.has("of"):
		kept["sig"] = sig
		kept["of"] = {}
	var of: Dictionary = kept["of"]
	if not of.has(province_code):
		of[province_code] = controller_among(repo, state, province_code,
			holdings_of_province(repo, state, province_code))
	return of[province_code]

## The controller of a province whose manors are held as `counts` ({family:
## count}), by the rule of controller_of: the live holdings, or a holding as it
## would be after a sale.
static func controller_among(repo: DataRepository, state: GameState, province_code: String,
		counts: Dictionary) -> String:
	if counts.is_empty():
		return ""
	var best := ""
	var most := -1
	var home := house_name_of(repo, province_code)
	if state != null and home == String(state.player_setup.get("house_was", "")):
		home = crown(state)
	var houses: Array = counts.keys()
	houses.sort()
	for h: String in houses:
		var n := int(counts[h])
		if n > most or (n == most and h == home):
			most = n
			best = h
	return best

## The crown's control stops at its realm: a foreign province whose manors
## the crown's house mostly holds by occupation is no crown province — no
## BUILD, FOCUS or world-delta path there.
static func crown_controls(repo: DataRepository, state: GameState, province_code: String) -> bool:
	var c := crown(state)
	return c != "" and MapOwnership.owner_of(repo, state, province_code) == repo.resolve_realm("player_realm") \
		and controller_of(repo, state, province_code) == c

## The provinces the crown controls, in code order — the crown's economy,
## the land it may build on, the ledger the model may touch; only provinces
## of the player's realm. Cached on the state per manor and province ownership.
static func controlled_provinces(repo: DataRepository, state: GameState) -> Array:
	if state == null:
		return []
	var c := StateCache.of(state, &"map_manors")
	var sig := hash([repo.get_instance_id(), state.manor_owner.hash(), state.manor_province.hash(),
		state.province_owner.hash(), crown(state), String(state.player_setup.get("house_was", ""))])
	if c.has("control") and int(c["control"]["sig"]) == sig:
		return c["control"]["provinces"]
	var out: Array = []
	var codes: Array = repo.provinces.keys()
	codes.sort()
	for code: String in codes:
		if crown_controls(repo, state, code):
			out.append(code)
	c["control"] = {"sig": sig, "provinces": out}
	return out

## The province the player's view opens on: the controlled province holding the realm's capital, else the first
## controlled one, else "".
static func home_province(repo: DataRepository, state: GameState) -> String:
	var held := controlled_provinces(repo, state)
	var realm: Kingdom = repo.kingdoms.get(repo.resolve_realm("player_realm"))
	var capital := realm.capital_burg if realm != null else ""
	for code: String in held:
		if repo.provinces[code].capital_burg == capital:
			return code
	return String(held[0]) if not held.is_empty() else ""

## {family: count} over a province's manors, live.
static func holdings_of_province(repo: DataRepository, state: GameState, province_code: String) -> Dictionary:
	var out: Dictionary = {}
	for id: int in manors_of_province(repo, province_code, state):
		var h := owner_of(repo, state, id)
		out[h] = int(out.get(h, 0)) + 1
	return out

## Every manor a house holds, ascending; the whole pack unless a kingdom is
## named, in which case only its provinces' manors.
static func manors_of_house(repo: DataRepository, state: GameState, family: String,
		kingdom_code: String = "") -> Array:
	# Kept between asks on everything the answer reads (the
	# month's settlement would walk all ~3,500 manors twice, ~3 ms a walk): the
	# moved manors and provinces, the conquered provinces, and what names the
	# crown (owner_of's default falls to it, default_owner).
	var key := [repo.get_instance_id(), repo.manors.size(), family, kingdom_code,
		state.manor_owner.hash() if state != null else 0,
		state.manor_province.hash() if state != null else 0,
		state.province_owner.hash() if state != null else 0,
		state.player_setup.hash() if state != null else 0, crown(state)]
	var cache := _state_cache(state, "house")
	if cache.has(key):
		return (cache[key] as Array).duplicate()
	var out: Array = []
	var ids: Array = repo.manors.keys()
	ids.sort()
	for id: int in ids:
		if kingdom_code != "" and MapOwnership.owner_of(repo, state, province_of(repo, id, state)) != kingdom_code:
			continue
		if owner_of(repo, state, id) == family:
			out.append(id)
	if cache.size() > 64:
		cache.clear()
	cache[key] = out.duplicate()
	return out

# ---- buying land ------------------------------------------

## Move a manor into another province: a manor bought across the border
## joins the realm's province it borders. Refuses an unknown manor or
## province, the province it is already in, and an empty reason; logs
## {tick, cell, annexed_from, annexed_to, reason}. Moving it back to its
## pack province drops the entry, so the state holds only what moved.
static func annex(repo: DataRepository, state: GameState, cell_id: int, province_code: String,
		reason: Variant) -> bool:
	if not is_manor(repo, cell_id) or not repo.provinces.has(province_code) or no_reason(reason):
		return false
	var from := province_of(repo, cell_id, state)
	if from == province_code:
		return false
	if province_code == province_of(repo, cell_id):
		state.manor_province.erase(str(cell_id))
	else:
		state.manor_province[str(cell_id)] = province_code
	ChangeLog.add(state.manor_log, Change.Entry.of(state.tick, str(cell_id), ChangeLog.ANNEXED, reason).between(from, province_code))
	return true

## The province of the player's realm a border manor would join: of the
## realm's provinces its cell touches, the one richest in gold — the most
## tax a month (RealmEconomy), ties to the code that sorts first. "" when
## the manor touches none.
static func annex_target(repo: DataRepository, state: GameState, cell_id: int) -> String:
	var realm := repo.resolve_realm("player_realm")
	var best := ""
	var best_tax := -1
	var seen: Dictionary = {}
	for n: int in ((repo.cells.get(cell_id, {}) as Dictionary).get("neighbor_ids", PackedInt32Array()) as PackedInt32Array):
		if not is_manor(repo, n):
			continue
		var p := province_of(repo, n, state)
		if p == "" or seen.has(p) or MapOwnership.owner_of(repo, state, p) != realm:
			continue
		seen[p] = true
		var tax := RealmEconomy.province(repo, state, p).tax
		if tax > best_tax or (tax == best_tax and p < best):
			best = p
			best_tax = tax
	return best

## How the crown may buy a manor.
## "own" — a manor in a province the crown controls; "domestic" — in another
## province of the realm that borders one the crown controls. Both are paid
## from the LORD's purse. "foreign" — a manor across the border whose cell
## touches the realm's land, paid from the CROWN's treasury and annexed into
## `province` (annex_target). Refused with the reason for anything else,
## the wildlands among it: no house holds a manor there, so nobody can sell it.
static func purchase_of(repo: DataRepository, state: GameState, cell_id: int) -> Purchase:
	var prov := province_of(repo, cell_id, state)
	if MapOwnership.owner_of(repo, state, prov) == repo.resolve_realm("player_realm"):
		var mine := controlled_provinces(repo, state)
		if prov in mine:
			return Purchase.of("own", prov)
		for other: String in province_neighbours(repo).get(prov, []):
			if other in mine:
				return Purchase.of("domestic", prov)
		return Purchase.none(Msg.make("order.refused.manor_not_bordering", {"manor": cell_id}))
	var target := annex_target(repo, state, cell_id)
	if target == "":
		return Purchase.none(Msg.make("order.refused.manor_abroad_not_touching", {"manor": cell_id}))
	if owner_of(repo, state, cell_id) == "":
		return Purchase.none(Msg.make("order.refused.manor_unheld", {"manor": cell_id}))
	return Purchase.of("foreign", target)

# ---- land and people --------------------------------------------------------

## Polygon area in native px².
static func area_of(repo: DataRepository, cell_id: int) -> float:
	var c := repo_cache(repo)
	if not c["area"].has(cell_id):
		var poly := MapEconomy.cell_polygon(repo, repo.cells.get(cell_id, {"vertex_ids": PackedInt32Array()}))
		var sum := 0.0
		for i in poly.size():
			var a := poly[i]
			var b := poly[(i + 1) % poly.size()]
			sum += a.x * b.y - b.x * a.y
		c["area"][cell_id] = absf(sum) * 0.5
	return c["area"][cell_id]

static func land_value_of(repo: DataRepository, cell_id: int) -> float:
	return MapEconomy.land_value(repo, repo.cells.get(cell_id, {}))

## area x land value: the manor's share of its province's country folk.
static func weight_of(repo: DataRepository, cell_id: int) -> float:
	var c := repo_cache(repo)
	if not c["weight"].has(cell_id):
		c["weight"][cell_id] = area_of(repo, cell_id) * maxf(land_value_of(repo, cell_id), 0.01)
	return c["weight"][cell_id]

static func _ledger(repo: DataRepository, state: GameState, path: String) -> float:
	var v: Variant = WorldLedger.value_of(repo, state, path)
	return float(v) if v != null else 0.0

## --- Integer people -----------------------------------
## People are whole and sum exactly to their province — people_of and
## people_table are the only reading.
##
## The province's country folk apportioned to its manors by weight with the
## largest-remainder method, so the manors sum EXACTLY to the province and
## no manor has a fraction of a person; its townsfolk the same way over its
## burgs. Cached on the state per (province, rural, urban, annexations):
## the two ledger figures are the only inputs that move.

## Largest remainder: every id gets the floor of its share, the units left
## go to the largest fractional remainders, ties to the id that comes first.
static func apportion(ids: Array, weights: PackedFloat64Array, total: int) -> Dictionary:
	var out: Dictionary = {}
	var sum := 0.0
	for w in weights:
		sum += w
	if ids.is_empty() or total <= 0 or sum <= 0.0:
		for id in ids:
			out[id] = 0
		return out
	var floors := PackedInt32Array()
	var rem := PackedFloat64Array()
	var given := 0
	for i in ids.size():
		var exact := float(total) * weights[i] / sum
		var f := int(floor(exact))
		floors.append(f)
		rem.append(exact - float(f))
		given += f
	var order: Array = range(ids.size())
	order.sort_custom(func(a: int, b: int) -> bool:
		return a < b if rem[a] == rem[b] else rem[a] > rem[b])
	for k in total - given:
		floors[order[k]] += 1
	for i in ids.size():
		out[ids[i]] = floors[i]
	return out

static func people_table(repo: DataRepository, state: GameState, province_code: String) -> Dictionary:
	var rural := int(roundf(_ledger(repo, state, "economy.provinces.%s.rural_population" % province_code)))
	var urban := int(roundf(_ledger(repo, state, "economy.provinces.%s.urban_population" % province_code)))
	var key := "%d|%s|%d|%d|%d" % [repo.get_instance_id(), province_code, rural, urban,
		0 if state == null else state.manor_province.hash()]
	var cache := _state_cache(state, "people")
	if cache.has(key):
		return cache[key]
	if cache.size() > 4096:
		cache.clear()
	var cells := manors_of_province(repo, province_code, state)
	var weights := PackedFloat64Array()
	for id: int in cells:
		weights.append(weight_of(repo, id))
	var out := apportion(cells, weights, rural)
	var burg_cells: Array = []
	var burg_weights := PackedFloat64Array()
	for id: int in cells:
		var burg := burg_of(repo, id)
		if burg != "":
			burg_cells.append(id)
			burg_weights.append(float(repo.burgs[burg].population))
	var town := apportion(burg_cells, burg_weights, urban)
	for id: int in town:
		out[id] = int(out[id]) + int(town[id])
	cache[key] = out
	return out

## A manor's people, whole. 0 for a cell that is no manor.
static func people_of(repo: DataRepository, state: GameState, cell_id: int) -> int:
	var province := province_of(repo, cell_id, state)
	return 0 if province == "" else int(people_table(repo, state, province).get(cell_id, 0))

# ---- price ------------------------------------------------------------------------

## How a house feels about the crown, -100..100: its voice's opinion
## (house_voice), 0 for a house with no voice at court (neither warm nor cold).
static func house_opinion(repo: DataRepository, state: GameState, family: String) -> int:
	var voice := house_voice(repo, state, family)
	return 0 if voice == "" else state.characters[voice].opinion

## The character whose opinion speaks for a house (house_voices), "" without one.
static func house_voice(repo: DataRepository, state: GameState, family: String) -> String:
	return String(house_voices(repo, state, [family]).get(family, ""))

## Who speaks for each of `families`, family -> character id, the same before
## and after a load: its councillor (the seats in the order of the seats table),
## else its first member in the order of the roles table, else its member with
## the first id; the dead speak for nobody, and a family without a voice has no
## entry. Nothing here depends on the order of `state.council` or
## `state.characters`. The court is read once for all of them and nothing is
## kept, so an appointment is heard at once.
static func house_voices(repo: DataRepository, state: GameState, families: Array) -> Dictionary:
	var out := {}
	for seat: String in repo.seats:
		__let_speak(state, String(state.council.get(seat, "")), families, out)
	for role in repo.roles:
		if out.size() == families.size():
			return out
		__let_speak(state, role.id, families, out)
	var first := {}
	for id: String in state.characters:
		if MilitaryIndex.is_dead(state, id):
			continue
		var family: String = state.characters[id].family_name
		if family in families and not out.has(family) and (not first.has(family) or id < String(first[family])):
			first[family] = id
	out.merge(first)
	return out

## Enters `id` as the voice of his family when it is asked for and has none.
static func __let_speak(state: GameState, id: String, families: Array, out: Dictionary) -> void:
	var c: Character = state.characters.get(id, null)
	if c != null and not MilitaryIndex.is_dead(state, id) and c.family_name in families and not out.has(c.family_name):
		out[c.family_name] = id

## What a manor is worth before anyone's feelings: people, output, buildings,
## and the land — MANOR_SYSTEM.md §5. Every figure comes off the one integer
## economy: whole people, and the units of goods the manor
## ships in a month as RealmEconomy has them cached — its chief good, its
## buildings' and its town's alike, which is what the ECONOMY column counts.
static func base_value_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	return value_of_line(repo, state, cell_id, RealmEconomy.line_of(repo, state, cell_id))

## The same for a caller that already holds the manor's month — the Manor
## Master, which reads a whole province's lines at once
## (RealmEconomy.lines_table) rather than one line per row.
static func value_of_line(repo: DataRepository, state: GameState, cell_id: int,
		line: Dictionary) -> float:
	var base := float(line.get("people", 0)) / 1000.0 * repo.bal("manor_price_per_1000") \
		+ float(line.get("units", 0)) * repo.bal("manor_price_per_unit") \
		+ ManorBuildings.building_cost(repo, state, cell_id) * repo.bal("manor_price_building_ratio")
	var land := 1.0 + (land_value_of(repo, cell_id) - 0.5) * repo.bal("manor_price_land_swing")
	return base * land

## The holding house's asking price to the crown: the value marked up by
## how little the house likes the crown (opinion -100..100 -> markup 0..max).
static func price_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	var opinion := house_opinion(repo, state, owner_of(repo, state, cell_id))
	var coolness := clampf((100.0 - float(opinion)) / 200.0, 0.0, 1.0)
	return round(base_value_of(repo, state, cell_id) * (1.0 + repo.bal("manor_markup_max") * coolness))

## What the crown gets selling a manor back to its province's house.
static func sell_price_of(repo: DataRepository, state: GameState, cell_id: int) -> float:
	return round(base_value_of(repo, state, cell_id) * repo.bal("manor_sell_ratio"))


## A target's point in whole metres: a town's burg, a manor's cell centre.
static func target_point_m(repo: DataRepository, kind: String, id: String) -> Vector2i:
	if kind == HostMind.KIND_TOWN:
		return town_point_m(repo, id) if repo.burgs.has(id) else MapCoords.pack_to_metres(repo, Vector2.ZERO)
	var cell := int(id)
	if not repo.cells.has(cell):
		return Vector2i.ZERO
	return MapCoords.pack_to_metres(repo, MapTerrain.cell_center(repo, repo.cells[cell]))


## A target's manor cell: a manor's own, a town's the manor that carries its
## burg (political/manors.csv burg_code); -1 for none.
static func target_cell(repo: DataRepository, kind: String, id: String) -> int:
	if kind != HostMind.KIND_TOWN:
		return int(id) if repo.manors.has(int(id)) else -1
	var kept := repo_cache(repo)   # burg code -> its manor cell
	if not kept.has("town_cells"):
		var map: Dictionary = {}
		var ids: Array = repo.manors.keys()
		ids.sort()
		for cell: int in ids:
			var b := burg_of(repo, cell)
			if b != "" and not map.has(b):
				map[b] = cell
		kept["town_cells"] = map
	return int((kept["town_cells"] as Dictionary).get(id, -1))


## A town's own point (its seat) in whole metres.
static func town_point_m(repo: DataRepository, town: String) -> Vector2i:
	return MapCoords.pack_to_metres(repo, repo.burgs[town].at)


## What lies at `px` (pack pixels), in words: its manor and province, or the open sea.
static func place_label(repo: DataRepository, state: GameState, px: Vector2) -> Variant:
	var cell := MapEconomy.cell_at(repo, px)
	if cell < 0 or not is_manor(repo, cell):
		return Msg.make("intel.open_sea")
	var prov := province_of(repo, cell, state)
	if prov == "":  # the wildlands: no province to name
		return label_of(repo, cell)
	return "%s (%s)" % [label_of(repo, cell), repo.province_label(prov)]


## A field's place in words, for the reasons and the report: the town's label, or what lies
## near the point.
static func field_label(repo: DataRepository, state: GameState, town: String, at: Vector2i) -> Variant:
	if town != "":
		return repo.burg_label(town)
	return place_label(repo, state, MapCoords.metres_to_pack(repo, at))


## The house of a province by the pack, as a bare family name: what Character.family_name and
## GameState.manor_owner carry.
static func house_name_of(repo: DataRepository, province_code: String) -> String:
	var bound := String(repo.house_bindings.get(province_code, ""))
	if bound != "":
		return bound
	var province: Province = repo.provinces.get(province_code)
	if province == null:
		return province_code
	return repo.burgs[province.capital_burg].label if repo.burgs.has(province.capital_burg) else province.label


## A town's own point in pack pixels; the origin for no such town.
static func burg_px(repo: DataRepository, town: String) -> Vector2:
	return repo.burgs[town].at if repo.burgs.has(town) else Vector2.ZERO


## The province `target` lies in NOW, "" for none (the sea, the wildlands, a flow).
static func province_at(repo: DataRepository, target: MapTarget, state: GameState) -> String:
	match target.kind:
		MapTarget.Kind.PROVINCE:
			return target.code
		MapTarget.Kind.MANOR, MapTarget.Kind.LANDMARK:
			return province_of(repo, target.cell, state)
		MapTarget.Kind.BURG:
			return repo.province_of_burg(target.code)
	var ground := MapEconomy.cell_at(repo, Vector2(target.at)) if target.at != MapTarget.NOWHERE else -1
	return province_of(repo, ground, state) if ground >= 0 else ""


## Where a letter to a province goes: its capital town, else its centre (pack px).
static func province_px(repo: DataRepository, code: String) -> Vector2:
	var province: Province = repo.provinces.get(code)
	if province == null:
		return Vector2.ZERO
	return repo.burgs[province.capital_burg].at if repo.burgs.has(province.capital_burg) else province.at


## The realm's home province as a letter is about it: at its capital town.
static func home_target(repo: DataRepository, state: GameState) -> MapTarget:
	var home := home_province(repo, state)
	return MapTarget.province(home).placed(province_px(repo, home))


## A province at its centre; nowhere for one the pack does not know.
static func province_target(repo: DataRepository, code: String) -> MapTarget:
	var target := MapTarget.province(code)
	return target.placed(repo.provinces[code].at) if repo.provinces.has(code) else target
