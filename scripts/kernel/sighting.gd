class_name Sighting
extends StateRecord
## What the crown last knew of the enemy — a unit seen, a spy's count, the
## border rumour of a host: a GHOST in GameState.sightings, kept
## ghost_keep_days. A unit's ghost is keyed by its unit code (a sight and a spy
## name units); the rumour names no unit, so its ghost is the HOST's, keyed
## HOST_KEY + the host code, and gives way to the first ghost of one of its
## units.
##
## One ghost is a record of this class (a StateRecord, KERNEL_INTERNALS.md §4):
## `kind`, the unit's or host's `code`, where it was (`x_m`, `y_m`), the `day`,
## the `source` and `men`, the estimate (0 for unknown). A newer one replaces it;
## it is never edited in place. What the crown sees now, and how a ghost comes and goes: Sight.

const SEEN := "seen"
const SPY := "spy"
const RUMOUR := "rumour"
const KIND_UNIT := "unit"
const KIND_HOST := "host"
## A host ghost's key: HOST_KEY + the host code.
const HOST_KEY := "host:"
## A map pick of a ghost's piece names GHOST_CODE + its key (Map3DLayerUnits);
## MapRegiments.army_card hands such a code to Sight.ghost_card.
const GHOST_CODE := "ghost:"
## Which source wins the same day: a sight over a spy over the rumour.
const _RANK := {RUMOUR: 0, SPY: 1, SEEN: 2}

const ALWAYS: Array[String] = ["kind", "code", "x_m", "y_m", "day", "source", "men"]

var kind := ""
var code := ""
var x_m := 0
var y_m := 0
var day := 0
var source := ""
var men := 0


func _always() -> Array[String]:
	return ALWAYS


static func make(of_kind: String, of_code: String, at: Vector2i, on_day: int, from: String, count: int) -> Sighting:
	var g := Sighting.new()
	g.kind = of_kind
	g.code = of_code
	g.x_m = at.x
	g.y_m = at.y
	g.day = on_day
	g.source = from
	g.men = count
	return g


static func from_dict(d: Dictionary) -> Sighting:
	var g := Sighting.new()
	g.read(d)
	return g


## Puts `entry` under `key` unless a ghost there is newer, or as new and of a
## better source (seen > spy > rumour). A unit's ghost takes its host's rumour
## ghost away.
static func record(state: GameState, key: String, ghost: Sighting) -> void:
	var old: Sighting = state.sightings.get(key)
	if old != null and (ghost.day < old.day
			or (ghost.day == old.day and int(_RANK.get(ghost.source, 0)) < int(_RANK.get(old.source, 0)))):
		return
	state.sightings[key] = ghost
	if ghost.kind == KIND_UNIT:
		var foe: Regiment = state.foes.get(ghost.code)
		var host := foe.host if foe != null else ""
		if host != "":
			state.sightings.erase(HOST_KEY + host)


## A unit's ghost where it stands now, today.
static func unit_entry(state: GameState, of_code: String, from: String, count: int) -> Sighting:
	var e: Regiment = state.foes[of_code]
	return make(KIND_UNIT, of_code, e.at(), state.absolute_day(), from, count)
