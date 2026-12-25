class_name LocationSystem
extends RefCounted
## Regions and locations (data/story/regions.csv, data/story/locations.csv): where the
## player currently stands, who is found there, and where they may move.
## Movement within one region is FREE — no tick, no cost; travel between
## regions is post-MVP and will cost time. Deterministic, no RNG, no Nodes.

const DEFAULT_LOCATION := "council_chamber"

## The place of `code`, null for none.
static func location(data: DataRepository, code: String) -> Location:
	return data.locations.get(code)

static func region_of(data: DataRepository, code: String) -> String:
	var place := location(data, code)
	return place.region_code if place != null else ""

## Free movement is allowed only to a real location in the SAME region as
## the current one (inter-region travel is a future, time-costing action).
static func can_move(data: DataRepository, state: GameState, code: String) -> bool:
	if not data.locations.has(code):
		return false
	return region_of(data, code) == region_of(data, state.current_location)

## Locations reachable for free from where the player stands, in CSV order.
static func reachable(data: DataRepository, state: GameState) -> Array:
	var out: Array = []
	var here_region := region_of(data, state.current_location)
	for code: String in data.locations:
		if data.locations[code].region_code == here_region:
			out.append(code)
	return out

## Character ids present at a location — only those alive in the roster, so
## content can list ids that a given campaign no longer has, and only those who
## have not left the court. The council chamber holds whoever has a seat, listed there or not
## (CouncilSeats).
static func occupants(data: DataRepository, state: GameState, code: String) -> Array:
	var out: Array = []
	var place := location(data, code)
	if place == null:
		return out
	for id: String in place.occupants:
		if state.characters.has(id) and not Character.LEFT_COURT in (state.characters[id] as Character).flags:
			out.append(id)
	if code == DEFAULT_LOCATION:
		for id: String in state.council.values():
			if not id in out:
				out.append(id)
	return out
