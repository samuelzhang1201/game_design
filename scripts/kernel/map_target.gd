class_name MapTarget
extends RefCounted
## One thing on the map somebody points at: what a click or the hover picks,
## what the map has selected, what a card or an order is about, the subject of a
## letter. `null` is nothing. Made by the constructor of its kind (`placed` or
## `on_map` right after it, where its place matters) and not changed
## afterwards, so it may be kept and shared.

enum Kind { MANOR, PROVINCE, BURG, REGIMENT, STACK, COURIER, KING, BATTLE, ROUTE, LANDMARK, HOUSE, POINT, LEDGER, FACTION, REALM }

## No place on the map: a target that was only named, or a flow of the LEDGER.
const NOWHERE := Vector2i(-1, -1)
## The king's character code (GameState.council, roles.csv).
const KING_CODE := "you"
## The kinds a letter may be about, by the word the save keeps.
const SAVED_KINDS := {"manor": Kind.MANOR, "province": Kind.PROVINCE, "burg": Kind.BURG,
	"regiment": Kind.REGIMENT, "point": Kind.POINT, "king": Kind.KING, "ledger": Kind.LEDGER,
	"faction": Kind.FACTION}

var kind: Kind = Kind.POINT
## A manor's, province's, burg's or regiment's code, a house's family, a LEDGER
## flow, a faction's id, a realm's kingdom, the first regiment of a stack or a march; "" when the kind has none.
var code := ""
## The cell of a manor or a landmark, -1 for any other kind.
var cell := -1
## The id of a courier or a battle, -1 for any other kind.
var id := -1
## The regiments meant: the one, those selected with it, or a closed stack's.
var codes: Array[String] = []
## Its place in whole pack px, NOWHERE when it was only named.
var at := NOWHERE


static func __of(p_kind: Kind, p_code := "", p_cell := -1, p_id := -1) -> MapTarget:
	var t := MapTarget.new()
	t.kind = p_kind
	t.code = p_code
	t.cell = p_cell
	t.id = p_id
	return t


static func manor(p_cell: int, manor_code := "") -> MapTarget:
	return __of(Kind.MANOR, manor_code, p_cell)


static func province(province_code: String) -> MapTarget:
	return __of(Kind.PROVINCE, province_code)


static func burg(burg_code: String) -> MapTarget:
	return __of(Kind.BURG, burg_code)


## A regiment, alone or with those selected `together` with it (itself among them).
static func regiment(regiment_code: String, together: Array = []) -> MapTarget:
	var t := __of(Kind.REGIMENT, regiment_code)
	t.codes.assign(together if not together.is_empty() else [regiment_code])
	return t


## A closed stack of far symbols: the regiment it is drawn as, and all of them.
static func stack(lead: String, members: Array) -> MapTarget:
	var t := __of(Kind.STACK, lead)
	t.codes.assign(members)
	return t


static func courier(courier_id: int) -> MapTarget:
	return __of(Kind.COURIER, "", -1, courier_id)


static func king() -> MapTarget:
	return __of(Kind.KING, KING_CODE)


static func battle(battle_id: int) -> MapTarget:
	return __of(Kind.BATTLE, "", -1, battle_id)


## The end of a regiment's committed march.
static func route(regiment_code: String) -> MapTarget:
	return __of(Kind.ROUTE, regiment_code)


## A high or a low point of the land.
static func landmark(p_cell: int) -> MapTarget:
	return __of(Kind.LANDMARK, "", p_cell)


static func house(family: String) -> MapTarget:
	return __of(Kind.HOUSE, family)


## Open ground, or the sea.
static func point(px: Vector2) -> MapTarget:
	return __of(Kind.POINT).placed(px)


## A governed flow of the LEDGER: an audit is about it, and it lies nowhere.
static func ledger(flow: String) -> MapTarget:
	return __of(Kind.LEDGER, flow)


## A faction at court: a letter is about it, and it lies nowhere.
static func faction(faction_id: String) -> MapTarget:
	return __of(Kind.FACTION, faction_id)


## A realm as a power the crown deals with: its page, not its land.
static func realm(kingdom: String) -> MapTarget:
	return __of(Kind.REALM, kingdom)


## This target, standing at `px`.
func placed(px: Vector2) -> MapTarget:
	at = Vector2i(roundi(px.x), roundi(px.y))
	return self


## This target where the map has it now: a manor at its cell's centre (its code
## with it), a province at its centre, a burg at its point, a regiment at the
## place it has reached. One the pack does not know stays NOWHERE.
func on_map(repo: DataRepository, state: GameState = null) -> MapTarget:
	match kind:
		Kind.MANOR:
			code = MapManors.code_of(repo, cell)
			if repo.cells.has(cell):
				placed(MapTerrain.cell_center(repo, repo.cells[cell]))
		Kind.PROVINCE:
			var row: Dictionary = repo.provinces.get(code, {})
			if not row.is_empty():
				placed(Vector2(float(row.get("center_x", 0.0)), float(row.get("center_y", 0.0))))
		Kind.BURG:
			var row: Dictionary = repo.burgs.get(code, {})
			if not row.is_empty():
				placed(Vector2(float(row["x"]), float(row["y"])))
		Kind.REGIMENT:
			placed(ArmyRoute.position_of(repo, state, Units.row(repo, code, state)))
	return self


func same_as(other: MapTarget) -> bool:
	return other != null and kind == other.kind and code == other.code and cell == other.cell \
		and id == other.id and at == other.at and codes == other.codes


## What tells it from another in a cache: a value, so an Array key finds it.
func key() -> Array:
	return [kind, code, cell, id, at]


## Its name: a data label, or a message (a sighted host's name) the reader
## words; "" for a kind the map gives no name.
func label(repo: DataRepository, state: GameState = null) -> Variant:
	match kind:
		Kind.BURG:
			return String(repo.burgs.get(code, {}).get("label", ""))
		Kind.REGIMENT:
			if code.begins_with(Sighting.GHOST_CODE) and state != null:
				var g: Sighting = state.sightings.get(code.trim_prefix(Sighting.GHOST_CODE))
				return "" if g == null else Sighting.label_of(repo, state, g)
			return Units.label_of(repo, code, state)
		Kind.MANOR:
			return MapManors.label_of(repo, cell)
		Kind.LANDMARK:
			# its name; the hover adds its lines (MapObjects.landmark_lines)
			return String(Elevation.landmark_at(repo, cell).get("name", ""))
	return ""


## The province it lies in NOW, "" for none (the sea, the wildlands, a flow).
func province_in(repo: DataRepository, state: GameState) -> String:
	match kind:
		Kind.PROVINCE:
			return code
		Kind.MANOR, Kind.LANDMARK:
			return MapManors.province_of(repo, cell, state)
		Kind.BURG:
			return String((repo.burgs.get(code, {}) as Dictionary).get("province_code", ""))
	var ground := MapEconomy.cell_at(repo, Vector2(at)) if at != NOWHERE else -1
	return MapManors.province_of(repo, ground, state) if ground >= 0 else ""


## The kingdom that holds it NOW, or whose unit it is; "" for none.
func realm_in(repo: DataRepository, state: GameState) -> String:
	var realm := ""
	match kind:
		Kind.KING:
			return repo.resolve_realm("player_realm")
		Kind.REGIMENT, Kind.STACK:
			realm = Units.realm_of(repo, code, state)
		Kind.BURG, Kind.PROVINCE, Kind.MANOR, Kind.LANDMARK:
			var prov := province_in(repo, state)
			realm = MapOwnership.owner_of(repo, state, prov) if prov != "" else ""
	return realm if repo.kingdoms.has(realm) else ""


## The LEDGER node that stands for it, "" when the LEDGER has none.
func ledger_node() -> String:
	match kind:
		Kind.MANOR:
			return "manor:%d" % cell
		Kind.PROVINCE:
			return "province:" + code
		Kind.BURG:
			return "town:" + code
		Kind.REGIMENT:
			return "regiment:" + code
	return ""


## A letter's subject as the save keeps it.
func to_dict() -> Dictionary:
	var px := at if at != NOWHERE else Vector2i.ZERO
	return {"kind": SAVED_KINDS.find_key(kind), "code": code, "cell": cell, "x": px.x, "y": px.y}


## A saved subject, read; a word no kind has is a point of the map.
static func from_dict(d: Dictionary) -> MapTarget:
	var t := __of(SAVED_KINDS.get(String(d.get("kind", "")), Kind.POINT), String(d.get("code", "")), int(d.get("cell", -1)))
	if t.kind == Kind.REGIMENT:
		t.codes.append(t.code)
	return t if t.kind in [Kind.LEDGER, Kind.FACTION] else t.placed(Vector2(float(d.get("x", 0)), float(d.get("y", 0))))


## Every field that is set, for a log line or a failed test.
func _to_string() -> String:
	var out := [Kind.find_key(kind)]
	if code != "": out.append(code)
	if cell >= 0: out.append("cell %d" % cell)
	if id >= 0: out.append("id %d" % id)
	if codes.size() > 1: out.append(str(codes))
	if at != NOWHERE: out.append(str(at))
	return "MapTarget(%s)" % ", ".join(out)
