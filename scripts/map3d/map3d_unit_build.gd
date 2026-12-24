class_name Map3DUnitBuild
extends RefCounted
## The regiments' pieces (Map3DLayerUnits' building): which are drawn, each
## built on first sight and anew when its figures' number changes or its battle
## begins or ends, the GHOSTS where the crown last knew a foe, and the pieces
## freed when no longer drawn (out of a battle, their men walk off the field
## first). It owns the pieces and the drawn set; where a piece stands is
## Map3DUnitWalk's, which it tells through its methods. View-only.

## A piece stands (built now or kept): its action is synced.
signal piece_ready(code: String)
## A piece is about to be freed: everything kept about `code` is forgotten.
signal dropped(code: String, piece: Map3DPiece)

const BattleGroupsView := preload("res://scripts/map3d/map3d_battle_groups.gd")

## The node the pieces stand under (the units layer).
var parent: Node3D
## The camera's view, whose size sets the pieces' (handed in at bind).
var cam: Map3DCameraView
## The layer's look, handed in at each refresh: figure spacing, a ghost's opacity, the flags.
var formation_gap := 1.6
var ghost_alpha := 0.35
var realm_flags: ArtTable
var national_standard: PackedScene
## Where the pieces stand (told through its methods) and the duels (a loss falls in one).
var walk: Map3DUnitWalk
var duels: Map3DDuelDriver

## code -> its Map3DPiece.
var pieces: Dictionary = {}
var live: Array = []  ## the codes drawn, in roster order
var roster_was: Array = []  ## the state the drawn set was last cut for (roster_key)
var same_state := false  ## the drawn set was last cut from the state it was cut from before
var _cold: Array[Map3DPiece] = []  ## the pieces whose players have looked up no clip yet (warm)
var leaving: Array[Map3DRally.Leaver] = []  ## men of units drawn no more, walking off a battlefield (Map3DRally.leave)


## What the drawn set reads: the state, its day, its regiments (orders, stances, fronts), foes, sightings, the tactics weighed, DEV MODE.
static func roster_key(ctx: Map3DContext, game: Map3DGameView) -> Array:
	var st := game.state()  # native hashes see same-day edits; worked out once a kernel revision (Map3DGameView.per_revision)
	return [st, game.per_revision(&"units", func() -> Array: return [st.absolute_day(), StateRecord.revision_of(st.regiments), StateRecord.revision_of(st.foes),
		st.sightings.hash(), StateRecord.revision_of(st.sightings), st.army_roster.hash(), st.military_rosters.hash(), StateRecord.revision_of(st.military_rosters),
		st.military_cohorts.hash(), StateRecord.revision_of_list(st.battles), st.province_owner.hash(), st.manor_owner.hash(), st.ai_hosts.hash(), StateRecord.revision_of(st.ai_hosts)]),
		ctx.repo.bal("battle_group_size"), game.weighed, game.dev] if st != null else [null, game.dev]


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
		if piece == null:
			continue
		var worn := [reg.get("kingdom_code", ""), Map3DCommanderRider.leads(reg, game.state()), realm_flags]
		if piece.in_battle() or piece.looks.worn != worn:  # a battle's figures come and go under one realm
			Map3DUnitDress.sync(ctx.repo, piece, reg, realm_flags, national_standard)  # standard, tunics
			piece.looks.worn = worn
		drawn[code] = true
		if not walk.has_position(code):
			walk.settle(ctx, cam, game, code, piece)
	# the GHOSTS (Map3DGameView.ghosts): where the crown last knew a foe, its unit's
	# piece (a host's: its first column's) as strong as it was reckoned then (one figure when
	# nobody knew), see-through, standing still
	for g: Dictionary in game.ghosts():
		var key := Sighting.GHOST_CODE + String(g["key"])
		var men := maxi(1, Map3DFormation.figures_of(ctx.repo, int(g["men"])))
		if pieces.has(key) and pieces[key].build.figures != men:
			drop(key)
		if not pieces.has(key) and build(ctx, key, Units.row(ctx.repo, Sighting.model_unit(
				game.state(), String(g["kind"]), String(g["code"])), game.state()), men) != null:
			Map3DCourierRide.fade((pieces[key] as Map3DPiece).build.node, ghost_alpha)
			var ghost := Map3DAnimator.row_of(ctx.repo.map3d_animation, Map3DSituations.GHOST_STANDING)
			Map3DUnitAction.play_row(ctx.repo, key, pieces[key], String(ghost["action"]), float(ghost["blend_s"]))
		if pieces.has(key):
			drawn[key] = true
			walk.put(key, ctx.to_world(ArmyRoute.metres_to_pack(ctx.repo, Vector2i(int(g["x_m"]), int(g["y_m"])))))
	for code: String in pieces.keys():  # no longer drawn: FREED, not hidden (hidden ones pile up)
		if not drawn.has(code): part(ctx, game, code)
	live = drawn.keys()


## The piece for a regiment, built on first sight; null for an arm with no model (a fleet).
func piece_of(ctx: Map3DContext, game: Map3DGameView, code: String) -> Map3DPiece:
	var reg := Units.row(ctx.repo, code, game.state())
	if reg.is_empty() or String(reg.get("is_naval", "0")) == "1":
		return null
	var sampled: Dictionary = BattleGroupsView.sample(ctx, game, code)
	var was: Map3DPiece = pieces.get(code)
	if sampled["mode"] == "groups":
		if was == null or not was.in_battle():
			var starts: Array[Map3DPiece.Stand] = []
			if same_state: starts = BattleGroupsView.starts_of(was)  # read before the block is dropped
			if was != null: drop(code)
			var built := BattleGroupsView.build(ctx.repo, reg, sampled, starts)
			parent.add_child(built.build.node)
			pieces[code] = built
			_cold.append(built)
		elif was.battle.sample_key != sampled["key"]:
			BattleGroupsView.sync(ctx.repo, reg, pieces[code], sampled, duels if same_state else null)  # a loss falls in the duel
		walk.put(code, Map3DUnitWalk.target_xz(ctx, game, reg))
		piece_ready.emit(code)
		return pieces[code]
	var left: Array[Map3DPiece.Stand] = []  # out of its battle: where its men stood, and the unit still where it was drawn
	if was != null and was.in_battle():
		if ArmySystem.fit_count(ctx.repo, game.state(), code) == 0:
			part(ctx, game, code)
			return null
		var fought: Vector2 = walk.position_of(code, Map3DUnitWalk.target_xz(ctx, game, reg))
		if same_state: left = Map3DRally.starts_of(was)
		drop(code)
		was = null
		if not left.is_empty(): walk.put(code, fought)
	var figures := Map3DFormation.figures_of(ctx.repo, ArmySystem.fit_count(ctx.repo, game.state(), code))
	if figures == 0:
		if pieces.has(code): drop(code)
		return null
	if was != null and was.build.figures == figures:
		piece_ready.emit(code)
		return was
	if was != null:  # a figure more or fewer: built anew
		was.build.node.queue_free()
		pieces.erase(code)
	if build(ctx, code, reg, figures) == null:
		return null
	Map3DRally.begin(pieces[code], left)
	piece_ready.emit(code)
	return pieces[code]


## Frees the piece of a unit drawn no more: out of a battle its men leave the field first (Map3DRally.leave).
func part(ctx: Map3DContext, game: Map3DGameView, code: String) -> void:
	var piece: Map3DPiece = pieces[code]
	if same_state and piece.in_battle() and piece.build.node.visible:
		var held := Units.record(game.state(), code)
		Map3DRally.leave(parent, leaving, piece, code, held == null or not held.tie.captured
			and ArmySystem.fit_count(ctx.repo, game.state(), code) == 0, ctx.repo, duels)
	drop(code)


## Frees `code`'s piece and has everything kept about it forgotten; rebuilt if it returns.
func drop(code: String) -> void:
	var piece: Map3DPiece = pieces[code]
	dropped.emit(code, piece)
	if same_state: Map3DRally.keep_fallen(piece.build.node, parent)
	piece.build.node.queue_free()
	pieces.erase(code)


## Builds the piece of `reg`, `figures` strong, as `pieces[key]`; null when its
## arm has no model.
func build(ctx: Map3DContext, key: String, reg: Dictionary, figures: int) -> Map3DPiece:
	var built := Map3DFormation.of_regiment(ctx.repo, reg, figures, formation_gap)
	if built == null:
		return null
	built.build.node.name = key.replace(":", "_")
	parent.add_child(built.build.node)  # no owner: never saved into the authored scene
	pieces[key] = built
	_cold.append(built)
	return built


## Each frame, shown or not: one new piece's players look up the tracks of their clips, so that
## the frame which first shows the pieces finds it done for all of them.
func warm() -> void:
	while not _cold.is_empty():
		var piece: Map3DPiece = _cold.pop_back()
		if is_instance_valid(piece.build.node) and piece.build.node.is_inside_tree():
			for anim: AnimationPlayer in piece.build.node.find_children("*", "AnimationPlayer", true, false):
				Map3DAnimator.by_hand(anim, true)  # before the look-up, which the change would undo (Map3DPoses)
				Map3DAnimator.warm(anim)
			return


## Each frame: the men of freed units walk off the field (a loaded state keeps none).
func step_leaving(ctx: Map3DContext, delta: float) -> void:
	Map3DRally.step_leaving(ctx.repo, leaving, pieces, delta if same_state else INF, ctx.height_at)
