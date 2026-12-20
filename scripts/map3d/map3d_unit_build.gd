class_name Map3DUnitBuild
extends RefCounted
## The regiments' pieces (Map3DLayerUnits' building): which are drawn, each
## built on first sight and anew when its strength crosses a tier or its battle
## begins or ends, the GHOSTS where the crown last knew a foe, and the pieces
## freed when no longer drawn (out of a battle, their men walk off the field
## first). It owns the pieces and the drawn set; where a piece stands is
## Map3DUnitWalk's, which it tells through its methods. View-only.

## A piece stands (built now or kept): its action is synced.
signal piece_ready(code: String)
## A piece is about to be freed: everything kept about `code` is forgotten.
signal dropped(code: String, piece: Dictionary)

const BattleGroupsView := preload("res://scripts/map3d/map3d_battle_groups.gd")

## The node the pieces stand under (the units layer).
var parent: Node3D
## The layer's look, handed in at bind: figure spacing, a ghost's opacity, the flags.
var formation_gap := 1.6
var ghost_alpha := 0.35
var realm_flags: ArtTable
var national_standard: PackedScene
## Where the pieces stand (told through its methods) and the duels (a loss falls in one).
var walk: Map3DUnitWalk
var duels: Map3DDuelDriver

## code -> {node, anims, height_m, half_w_m, extent, figures, ...} — model metres.
var pieces: Dictionary = {}
var live: Array = []  ## the codes drawn, in roster order
var roster_was: Array = []  ## the state the drawn set was last cut for (roster_key)
var same_state := false  ## the drawn set was last cut from the state it was cut from before
var leaving: Array = []  ## men of units drawn no more, walking off a battlefield (Map3DRally.leave)


## What the drawn set reads: the state, its day, its regiments (orders, stances, fronts), foes, sightings, DEV MODE.
static func roster_key(ctx: Map3DContext, game: Map3DGameView) -> Array:
	var st := game.state()  # native hashes see same-day edits; worked out once a kernel revision (Map3DContext.per_revision)
	return [st, game.per_revision(&"units", func() -> Array: return [st.absolute_day(), st.regiments.hash(), st.foes.hash(),
		st.sightings.hash(), st.army_roster.hash(), st.military_rosters.hash(), UnitRoster.revision_of(st.military_rosters),
		st.military_cohorts.hash(), st.battles.hash(), st.province_owner.hash(), st.manor_owner.hash(), st.ai_hosts.hash()]),
		ctx.repo.bal("battle_group_size"), game.dev] if st != null else [null, game.dev]


## Re-cut the drawn set when the state it reads moved; true when it did.
func recut(ctx: Map3DContext, game: Map3DGameView) -> bool:
	var key := roster_key(ctx, game)
	if key == roster_was:
		return false
	same_state = not roster_was.is_empty() and roster_was[0] == key[0]  # a loaded state walks nobody in
	roster_was = key
	_cut(ctx, game)
	return true


## The pieces to draw: every regiment the context gives, then the ghosts; the rest freed.
func _cut(ctx: Map3DContext, game: Map3DGameView) -> void:
	var drawn: Dictionary = {}
	for reg: Dictionary in game.regiments():
		var code := String(reg["regiment_code"])
		var piece := piece_of(ctx, game, code)
		if piece.is_empty():
			continue
		Map3DUnitDress.sync(ctx.repo, piece, reg, realm_flags, national_standard)  # standard, tunics
		drawn[code] = true
		if not walk.has_position(code):
			walk.put(code, Map3DUnitWalk.target_xz(ctx, game, reg))
	# the GHOSTS (Map3DContext.ghosts): where the crown last knew a foe, its unit's
	# piece (a host's: its first column's) at full strength, see-through, standing still
	for g: Dictionary in game.ghosts():
		var key := Sighting.GHOST_CODE + String(g["key"])
		if not pieces.has(key) and not build(ctx, key, Units.row(ctx.repo, Sighting.model_unit(
				game.state(), g), game.state()), Map3DFormation.tier_of(ctx.repo, 1000)).is_empty():
			Map3DCourierRide.apply(pieces[key], ghost_alpha)
			var ghost := Map3DAnimator.row_of(ctx.repo.map3d_animation, Map3DSituations.GHOST_STANDING)
			pieces[key]["blend_s"] = float(ghost["blend_s"])
			Map3DUnitAction.play(ctx.repo, key, pieces[key], String(ghost["action"]))
		if pieces.has(key):
			drawn[key] = true
			walk.put(key, ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i(int(g["x_m"]), int(g["y_m"])))))
	for code: String in pieces.keys():  # no longer drawn: FREED, not hidden (hidden ones piled up, perf P0 2026-10-11)
		if not drawn.has(code): part(ctx, game, code)
	live = drawn.keys()


## The piece for a regiment, built on first sight; {} for an arm with no model (a fleet).
func piece_of(ctx: Map3DContext, game: Map3DGameView, code: String) -> Dictionary:
	var reg := Units.row(ctx.repo, code, game.state())
	if reg.is_empty() or String(reg.get("is_naval", "0")) == "1":
		return {}
	var sampled: Dictionary = BattleGroupsView.sample(ctx, game, code)
	if sampled.is_empty(): sampled = {"mode": "fallback"}
	if sampled["mode"] == "invalid":
		if pieces.has(code): drop(code)
		return {}
	if sampled["mode"] == "groups":
		if pieces.get(code, {}).get("layout", "") != "physical_groups":
			var starts := BattleGroupsView.starts_of(pieces.get(code, {})) if same_state else []  # read before the block is dropped
			if pieces.has(code): drop(code)
			var built := BattleGroupsView.build(ctx.repo, reg, sampled, starts)
			parent.add_child(built["node"])
			pieces[code] = built
		elif pieces[code].get("sample_key", []) != sampled["key"]:
			BattleGroupsView.sync(ctx.repo, reg, pieces[code], sampled, duels if same_state else null)  # a loss falls in the duel
		walk.put(code, Map3DUnitWalk.target_xz(ctx, game, reg))
		piece_ready.emit(code)
		return pieces[code]
	var left: Array = []  # out of its battle: where its men stood, and the unit still where it was drawn
	if pieces.get(code, {}).get("layout", "") == "physical_groups":
		if ArmySystem.fit_count(ctx.repo, game.state(), code) == 0:
			part(ctx, game, code)
			return {}
		var fought: Vector2 = walk.position_of(code, Map3DUnitWalk.target_xz(ctx, game, reg))
		left = Map3DRally.starts_of(pieces[code]) if same_state else []
		drop(code)
		if not left.is_empty(): walk.put(code, fought)
	var layout := Map3DFormation.layout_of(ctx.repo, game.state(), code)
	var tier := Map3DFormation.fit_tier(ctx.repo, ArmySystem.fit_count(ctx.repo, game.state(), code), layout)
	if int(tier.figures) == 0:
		if pieces.has(code): drop(code)
		return {}
	if int(pieces.get(code, {}).get("figures", -1)) == (tier["slots"] as Array).size() \
			and String(pieces.get(code, {}).get("layout", "")) == layout:
		piece_ready.emit(code)
		return pieces[code]
	if pieces.has(code):  # its strength crossed a tier or it formed a line: built anew
		(pieces[code]["node"] as Node3D).queue_free()
		pieces.erase(code)
	if build(ctx, code, reg, tier, layout).is_empty():
		return {}
	Map3DRally.begin(pieces[code], left)
	piece_ready.emit(code)
	return pieces[code]


## Frees the piece of a unit drawn no more: out of a battle its men leave the field first (Map3DRally.leave).
func part(ctx: Map3DContext, game: Map3DGameView, code: String) -> void:
	if same_state and pieces[code].get("layout", "") == "physical_groups" and (pieces[code]["node"] as Node3D).visible:
		var held := Units.record(game.state(), code)
		Map3DRally.leave(parent, leaving, pieces[code], code, held.is_empty() or not bool(held.get("captured", false))
			and ArmySystem.fit_count(ctx.repo, game.state(), code) == 0, ctx.repo, duels)
	drop(code)


## Frees `code`'s piece and has everything kept about it forgotten; rebuilt if it returns.
func drop(code: String) -> void:
	dropped.emit(code, pieces[code])
	if same_state: Map3DRally.keep_fallen(pieces[code]["node"], parent)
	(pieces[code]["node"] as Node3D).queue_free()
	pieces.erase(code)


## Builds the piece of `reg` in formation `tier` as `pieces[key]`; {} when its
## arm has no model.
func build(ctx: Map3DContext, key: String, reg: Dictionary, tier: Dictionary, layout := Map3DFormation.BLOCK) -> Dictionary:
	var built := Map3DFormation.of_regiment(ctx.repo, reg, tier, formation_gap, layout)
	if built.is_empty():
		return {}
	(built["node"] as Node3D).name = key.replace(":", "_")
	parent.add_child(built["node"])  # no owner: never saved into the authored scene
	pieces[key] = built
	return built


## Each frame: the men of freed units walk off the field (a loaded state keeps none).
func step_leaving(ctx: Map3DContext, delta: float) -> void:
	Map3DRally.step_leaving(ctx.repo, leaving, pieces, delta if same_state else INF, ctx.height_at)
