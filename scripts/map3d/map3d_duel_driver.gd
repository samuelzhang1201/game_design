class_name Map3DDuelDriver
extends RefCounted
## Plays the front ranks' blows on the drawn battle blocks, once a frame from Map3DLayerUnits.step.
## A figure strikes only in a fight the kernel fights today (BattleEngagement.pairs): the front men
## of its two blocks pair with the foe before them, standing where their blocks stand them. A paired
## figure leaves its piece's action for its pair's turns: one schedule drives both, so the strike
## and the reply meet; the duel's own clock stops with the game's and runs in real seconds at any
## speed. At a turn's contact instant both hold a hit-stop (Map3DImpact), a pooled burst shows
## (Map3DImpactBursts), the struck one plays its HIT or BLOCK where it stands and the contact is
## told (`take_impacts`); the archers' arrows fly in `volleys`. Everyone else stands ready. The
## driver keeps the pairs and runs the frame; who pairs is Map3DDuelPairing's, a figure's claims
## Map3DDuelPace's, a pair's turns Map3DDuelBout's, the fallen Map3DDuelFalls'.

var _pairs: Dictionary[String, Map3DDuelBout.Pair] = {}  ## by Map3DDuelPairing.key_of
var _loose: Dictionary[String, Map3DDuellist] = {}  ## by key: figures striking on their own (Fight.loose)
var falls := Map3DDuelFalls.new()  ## the fallen bodies
var _impacts: Array[Map3DDuelBout.Blow] = []  ## this frame's contacts (take_impacts)
var bursts: Map3DImpactBursts  ## the meeting-point bursts; made by `step` on first use (none in a bare run)
var sound := Map3DUnitSound.new()  ## the blows' clash and thud, sounded from `step`
var volleys := Map3DVolleys.new()  ## the archers' drawn arrows, flown from `step`


## The blows that met in the last frame run; drained (the unit sounds play them).
func take_impacts() -> Array[Map3DDuelBout.Blow]:
	var out := _impacts
	_impacts = []
	return out


func is_duelling(anim: AnimationPlayer) -> bool:
	return is_instance_valid(anim) and anim.has_meta("duel")


func pair_time(key: String) -> float:
	return _pairs[key].t if _pairs.has(key) else 0.0


## The pairs fighting now, by key (tests).
func pair_keys() -> Array[String]: return _pairs.keys()


## The slots of `code` now in a duel.
func paired_slots(code: String) -> Array[int]:
	var out: Array[int] = []
	for p: Map3DDuelBout.Pair in _pairs.values():
		for f in p.figs:
			if f.code == code:
				out.append(f.slot)
	return out


func step(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, delta: float) -> void:
	if ctx == null or game.state() == null:
		return
	var tune := tune_of(ctx.repo)
	if cam.camera != null:
		tune["eye"] = cam.camera.global_position
	if bursts == null and not pieces.is_empty():
		var node: Variant = (pieces.values()[0] as Map3DPiece).build.node
		if is_instance_valid(node) and (node as Node3D).get_parent() is Node3D:
			bursts = Map3DImpactBursts.new((node as Node3D).get_parent(), GameArt.table(GameArt.IMPACT_BURSTS),
				int(ctx.repo.bal("map3d_impact_burst_max")))
	falls.watch(game.state())
	run(gather(ctx, game, pieces), delta, game.clock_speed() > 0, tune)
	sound.play_swings(ctx.repo, cam.camera)
	sound.play_impacts(ctx.repo, cam.camera, take_impacts())
	volleys.step(ctx, cam, game, pieces, delta)


static func tune_of(repo: DataRepository) -> Dictionary:
	var out := {"chain_lo": repo.bal("map3d_unit_chain_rest_min_s"), "chain_hi": repo.bal("map3d_unit_chain_rest_max_s")}
	for key: String in ["steal", "double", "hit", "rest_min_s", "rest_max_s", "open_max_s"]:
		out[key.trim_suffix("_s")] = repo.bal("map3d_duel_" + key)
	out["fall_hold"] = repo.bal("map3d_fall_hold_s")
	out["fall_fade"] = repo.bal("map3d_fall_fade_s")
	out["fall_apart"] = repo.bal("map3d_fall_apart_s")
	out["fall_fan"] = deg_to_rad(repo.bal("map3d_fall_fan_deg"))
	out["fall_aside"] = repo.bal("map3d_fall_aside_h")
	out["rows"] = repo.map3d_animation  # which clip a halt and a fall play (Map3DAnimator.pick)
	out.merge(Map3DImpact.tune_of(repo))
	out["near_m"] = repo.bal("map3d_impact_near_m")
	out["at_h"] = repo.bal("map3d_impact_at_h")
	return out


## The men a unit lost at once fall one after the other, `fall_apart` seconds between them.
func lose(men: Array[Map3DPiece], art: Dictionary, tune: Dictionary, battle: int) -> void:
	for i in men.size():
		fall(men[i], art, tune, battle, i * float(tune["fall_apart"]))


## A body falls (Map3DDuelFalls.fall); a man shot down outside a duel is struck by an arrow as he falls.
func fall(child: Map3DPiece, art: Dictionary, tune: Dictionary, battle := -1, wait_s := 0.0) -> void:
	var duelled := _pairs.values().any(func(p: Map3DDuelBout.Pair) -> bool:
		return p.figs.any(func(f: Map3DDuellist) -> bool: return is_same(f.child, child)))
	if falls.fall(child, art, tune, battle, wait_s) and not duelled:
		volleys.pierce(child)


## The fights the kernel fights today, each with the front figures of its two blocks that are drawn
## and stand in their places. Those who strike with no foe of their own before them are `loose`: a
## storm's stormers, who strike at the defences, and a main block whose arm has no duel (the king's).
static func gather(ctx: Map3DContext, game: Map3DGameView, pieces: Dictionary) -> Array[Map3DDuelPairing.Fight]:
	var out: Array[Map3DDuelPairing.Fight] = []
	var st := game.state()
	var battles: Dictionary = {}
	for code: String in pieces:
		if (pieces[code] as Map3DPiece).in_battle() and not code.begins_with(Sighting.GHOST_CODE):
			var battle := BattleSystem.battle_of(st, code)
			if not battle.is_empty():
				battles[int(battle.get("id", 0))] = battle  # a hand-built battle may carry none
	for id: int in battles:
		for pair in Map3DBattleGroups.fights(ctx, game, battles[id]):
			var fight := Map3DDuelPairing.Fight.new()
			fight.a = __front(ctx.repo, pieces, String(pair["att"]))
			fight.b = __front(ctx.repo, pieces, String(pair["def"]))
			for side: String in BattleSystem.SIDES:
				for code: String in BattlePairs.fighters(pair, side):
					var storms: bool = pair["kind"] == "storm" and side == "att"
					var mute: bool = code == pair[side] and pieces.has(code) \
						and not Map3DDuel.strikes(ctx.repo.army_art.get((pieces[code] as Map3DPiece).build.model, {}))
					if (storms or mute) and pieces.has(code) and not BattleLines.is_shooter(ctx.repo, st, code):
						fight.loose.append_array(__front(ctx.repo, pieces, code, false))
			out.append(fight)
	for code: String in pieces:  # the horse out on their ride, at the men they have come to
		var piece: Map3DPiece = pieces[code]
		var ride := piece.battle.ride if piece.in_battle() else null
		if ride != null and ride.t >= ride.first_blow and ride.t < ride.strikes.y:
			var fight := Map3DDuelPairing.Fight.new()
			fight.a = __standing(ctx.repo, pieces, code, true, func(group: Map3DPiece.Group) -> bool: return group.figure.figure.rider != null and group.figure.figure.rider.strikes)
			# those who have turned to them, and before a charge the front rank besides
			fight.b = __standing(ctx.repo, pieces, ride.struck, true, func(group: Map3DPiece.Group) -> bool:
				return not is_nan(group.figure.figure.look) or (ride.tactic in ["", "charge"] and group.place.rank == 0))
			for f in fight.a:
				f.at_once = true
			out.append(fight)
	return out


## The front figures of `code`'s block that stand in their places; `duel`: only those that can duel.
static func __front(repo: DataRepository, pieces: Dictionary, code: String, duel := true) -> Array[Map3DDuellist]:
	return __standing(repo, pieces, code, duel, func(group: Map3DPiece.Group) -> bool: return group.role == "front" and group.figure.figure.rider == null)


## Those of `code`'s block whom `picked` names and who stand still; `duel`: only those that can duel.
static func __standing(repo: DataRepository, pieces: Dictionary, code: String, duel: bool, picked: Callable) -> Array[Map3DDuellist]:
	var out: Array[Map3DDuellist] = []
	var piece: Map3DPiece = pieces.get(code)
	if piece == null or not piece.in_battle():
		return out
	var art: Dictionary = repo.army_art.get(piece.build.model, {})
	for group: Map3DPiece.Group in piece.battle.groups:
		var child := group.figure
		var fig := child.figure
		if not picked.call(group) or fig.walking or fig.at == null or child.build.anims.is_empty() \
				or (duel and not can_duel(child, art, child.build.anims[0])):
			continue
		var f := Map3DDuellist.new(code, group.slot)
		f.child = child
		f.anim = child.build.anims[0]
		f.piece = piece
		f.art = art
		f.xz = fig.at.xz
		f.yaw = fig.at.yaw
		f.h = child.build.height_m * child.build.node.global_basis.get_scale().y
		out.append(f)
	return out


## One frame of every duel.
func run(fights: Array[Map3DDuelPairing.Fight], delta: float, running: bool, tune: Dictionary) -> void:
	_impacts.clear()
	var wanted := Map3DDuelPairing.pair_up(fights, _pairs)
	var held: Array[AnimationPlayer] = []  # the figures that fight on, by their player: a man may have changed his place
	for key in wanted:
		for f: Map3DDuellist in wanted[key]:
			held.append(f.anim)
	var loose: Dictionary[String, Map3DDuellist] = {}
	for fight in fights:
		for f in fight.loose:
			if not f.anim in held:
				loose[f.key] = f
	for f in loose.values() as Array[Map3DDuellist]:
		held.append(f.anim)
	for key: String in _pairs.keys():
		if not wanted.has(key):
			for f in _pairs[key].figs:
				__let_go(f, held, tune)
			_pairs.erase(key)
	for f in _loose.values() as Array[Map3DDuellist]:
		__let_go(f, held, tune)
	__strike_loose(loose, running, tune)
	for key in wanted:
		__fight_on(key, wanted[key], tune)
	for key: String in _pairs:
		Map3DDuelBout.advance(_pairs[key], key, delta, running, tune, _impacts, bursts, sound.swings)
	falls.step(delta, running, tune)


## A figure whose fight is over takes its piece's own action again, unless it fights on (`held`), fell or was freed.
func __let_go(f: Map3DDuellist, held: Array[AnimationPlayer], tune: Dictionary) -> void:
	if is_instance_valid(f.anim) and not f.anim in held and f.anim.has_meta("duel") and not f.anim.has_meta("fallen"):
		Map3DDuelPace.hand_back(f.anim, f.piece, f.key, tune)


## The figures that strike on their own play their arm's blows (its ATTACK, chained when it chains).
func __strike_loose(loose: Dictionary[String, Map3DDuellist], running: bool, tune: Dictionary) -> void:
	for key in loose:
		var f := loose[key]
		if not _loose.has(key) or not is_same(_loose[key].anim, f.anim) or not f.anim.has_meta("duel"):
			f.anim.remove_meta("duel")
			Map3DDuelPace.act(f.anim, f.piece, "ATTACK", key, tune)
			f.anim.set_meta("duel", true)
		f.anim.speed_scale = 1.0 if running else 0.0
	_loose = loose


## Pair `key` of this frame's `figs`: begun, or its turn carried on.
func __fight_on(key: String, figs: Array[Map3DDuellist], tune: Dictionary) -> void:
	if not _pairs.has(key):
		# each pair opens after its own hashed guard, so a front never strikes in unison
		var at_once := figs.any(func(f: Map3DDuellist) -> bool: return f.at_once)
		_pairs[key] = Map3DDuelBout.Pair.new(figs, 0.0 if at_once else -Map3DMarchLag.unit(key + "|open") * float(tune["open_max"]))
		for f in figs:
			Map3DDuelPace.claim(f, tune)
		Map3DDuelBout.begin(_pairs[key], key, tune)
		return
	var pair := _pairs[key]
	var was := pair.figs
	pair.figs = figs
	Map3DDuelMelee.follow(pair)
	if figs.any(func(f: Map3DDuellist) -> bool: return not f.anim.has_meta("duel")) \
			or not is_same(was[0].anim, figs[0].anim) or not is_same(was[1].anim, figs[1].anim):
		for f in figs:  # a figure built again, or another in its place (a fall): claimed, the turn restarted on it
			Map3DDuelPace.claim(f, tune)
		pair.t = 0.0
		pair.hold = 0.0
		Map3DDuelBout.begin(pair, key, tune)


## Whether a figure can duel, worked out once per AnimationPlayer and kept on its group child.
static func can_duel(child: Map3DPiece, art: Dictionary, anim: AnimationPlayer) -> bool:
	var fig := child.figure
	if fig.duels_for != anim.get_instance_id():
		fig.duels_for = anim.get_instance_id()
		fig.duels = Map3DDuel.duels(art, anim)
	return fig.duels
