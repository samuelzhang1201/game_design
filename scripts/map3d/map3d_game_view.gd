class_name Map3DGameView
extends RefCounted
## The game the 3D map draws, for the parts that read it (docs/architecture/MAP3D.md):
## the live state, the clock's speed, the day's share run and the kernel's revision
## (the screen's feed, Map3DFeed), DEV MODE, and what the map may see of the regiments
## (Map3DSight: the player's own, foes under the fog, the ghosts). The view fills it;
## a part that reads it gets this at bind, nothing else of the map's.

var repo: DataRepository
## DEV MODE (the pause menu's switch): every realm's
## regiments on the map, not only the player's.
var dev := false
## -> GameState. The view passes the autoload's state getter; a preview a blank
## state. (Spelling the autoload out here would trip the no-autoload scan in
## tests/map3d/test_map3d_preview.gd, which is the point of it.)
## Unset (the default), the state is null.
var state_fn: Callable = Callable()
## -> int, the clock's speed. Unset: 0 (paused).
var clock_fn: Callable = Callable()
## -> float, the share of the day already run (PlayClock.banked: past 1, or under 0, as a
## day settles late or early). Unset: 0.
var day_fn: Callable = Callable()
## -> int, the kernel's revision (Kernel.revision): the state changes only when it moves.
## Unset (a state with no kernel: tests, the title): per_revision works its answer out every call.
var revision_fn: Callable = Callable()
## -> bool, whether the kernel is part-way through a day (PlayClock.settling). Unset: no.
## The day goes on on the map meanwhile: a part walks what it already knows of the day
## (its march, its ride) and takes nothing new from the state.
var settling_fn: Callable = Callable()
var sight := Map3DSight.new()  ## what the crown sees, kept while nothing moves: KingMapBridge reads it too
var _revised: Array = []  ## the [state, revision] _per_revision holds answers for
var _per_revision: Dictionary = {}


func _init(p_repo: DataRepository) -> void:
	repo = p_repo


func state() -> GameState: return state_fn.call() if state_fn.is_valid() else null
func clock_speed() -> int: return int(clock_fn.call()) if clock_fn.is_valid() else 0
func settling() -> bool: return bool(settling_fn.call()) if settling_fn.is_valid() else false
func day_share() -> float: return clampf(float(day_fn.call()), 0.0, 1.0) if day_fn.is_valid() else 0.0
## The same, under 0 for a day that came early: a march begins the moment its day does.
func march_share() -> float: return minf(float(day_fn.call()), 1.0) if day_fn.is_valid() else 0.0
## The same round the clock: it runs on from one day into the next (the sun).
func day_round() -> float: return fposmod(float(day_fn.call()), 1.0) if day_fn.is_valid() else 0.0


## What `make` returns for the state now, worked out once a kernel revision and kept under
## `name` (KERNEL_INTERFACE §6.3: a view decides what changed on a new revision, not each
## frame); every call when no revision is fed. What it returns is shared: read, never edited.
func per_revision(name: StringName, make: Callable) -> Variant:
	var rev := int(revision_fn.call()) if revision_fn.is_valid() else -1
	if rev < 0:
		return make.call()
	var now := [state(), rev]
	if now != _revised:
		_revised = now
		_per_revision.clear()
	if not _per_revision.has(name):
		_per_revision[name] = make.call()
	return _per_revision[name]


## The units the map draws, a foe under the fog, the ghosts: Map3DSight.
func regiments() -> Array:
	return per_revision(&"regiments_dev" if dev else &"regiments", func() -> Array: return sight.regiments(repo, state(), dev))
func fogged(code: String) -> bool: return not dev and ArmySystem.is_foe(state(), code)
func ghosts() -> Array: return [] if dev else Sighting.ghosts(repo, state())
## The couriers on the road, as they stood at the kernel's last revision.
func couriers() -> Array:
	return per_revision(&"couriers", func() -> Array: return state().couriers.duplicate(true)) if state() != null else []
