class_name Map3DDuelDriver
extends RefCounted
## Plays the front-rank duels (Map3DDuel) on the drawn battle groups, once a frame from Map3DLayerUnits.step. A paired figure leaves its chain (Map3DClipChain) for its pair's turns: one schedule drives both figures, so
## the strike and the reply meet; the duel's own clock stops with the game's and runs in real seconds at any speed. Each figure of a pair steps toward the other (`duel_offset`, `duel_yaw` on its group child, which
## Map3DBattleGroups walks it to), and before each turn's blow on to that blow's reach (`reach_offset`, Map3DDuelMelee.lay) — the saved point never moves. Every step (in, to a blow's reach, back out once released, a tail
## man's up) walks its MARCH paced to the ground it covers (`step_rate`), backwards when it backs away. Every blow lands: at the turn's contact instant both figures hold a hit-stop (Map3DImpact), a pooled burst shows
## (Map3DImpactBursts), the struck one plays its HIT or BLOCK where it stands and the contact is told (`take_impacts`); the archers' arrows fly in `volleys`. The driver keeps the pairs and the figures stepping or waiting
## and runs the frame; who pairs is Map3DDuelPairing's, a figure's steps and claims Map3DDuelPace's, a pair's turns Map3DDuelBout's, the fallen Map3DDuelFalls'.

var _pairs: Dictionary[String, Map3DDuelBout.Pair] = {}  ## by "code:slot|code:slot"
var falls := Map3DDuelFalls.new()  ## the fallen bodies and the losses shown (Map3DDuelFalls)
var _stepping: Array[Map3DDuellist] = []  ## released figures walking back to their saved point, handed back on arrival
var _waiting: Dictionary[String, Map3DDuellist] = {}  ## by key: front figures left unpaired, guarding toward a foe
var _impacts: Array[Map3DDuelBout.Blow] = []  ## this frame's contacts (take_impacts)
var bursts: Map3DImpactBursts  ## the meeting-point bursts; made by `step` on first use (none in a bare run)
var scrum := Map3DDuelScrum.new()  ## the mixed fight's areas and points
var sound := Map3DUnitSound.new()  ## the blows' clash and thud, sounded from `step`
var volleys := Map3DVolleys.new()  ## the archers' drawn arrows, flown from `step`


## The blows that met in the last frame run; drained (the unit sounds play them).
func take_impacts() -> Array[Map3DDuelBout.Blow]:
	var out := _impacts
	_impacts = []
	return out


func is_duelling(anim: AnimationPlayer) -> bool:
	return is_instance_valid(anim) and anim.has_meta("duel")


func scrum_targets(id: int) -> Dictionary: return scrum.targets(id)  ## battle `id`'s figure key -> point (tests, bench)
func scrum_lanes(id: int) -> Array: return scrum.lanes_of(id)  ## battle `id`'s pairings and zones


func pair_time(key: String) -> float:
	return _pairs[key].t if _pairs.has(key) else 0.0


## The slots of `code` now in a duel.
func paired_slots(code: String) -> Array[int]:
	var out: Array[int] = []
	for p: Map3DDuelBout.Pair in _pairs.values():
		for f in p.figs:
			if f.code == code:
				out.append(f.slot)
	return out


func step(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, delta: float, place: Callable) -> void:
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
	for code: String in run(gather(ctx, game, pieces), delta, game.clock_speed() > 0, tune):
		if pieces.has(code):
			place.call(code, pieces[code])
	sound.play_swings(ctx.repo, cam.camera); sound.play_impacts(ctx.repo, cam.camera, take_impacts())
	volleys.step(ctx, cam, game, pieces, delta)


static func tune_of(repo: DataRepository) -> Dictionary:
	var out := {"chain_lo": repo.bal("map3d_unit_chain_rest_min_s"), "chain_hi": repo.bal("map3d_unit_chain_rest_max_s")}
	for key: String in ["steal", "double", "hit", "rest_min_s", "rest_max_s", "open_max_s", "reach_h", "close_h", "step_max_h"]:
		out[key.trim_suffix("_s")] = repo.bal("map3d_duel_" + key)
	out["fall_hold"] = repo.bal("map3d_fall_hold_s"); out["fall_fade"] = repo.bal("map3d_fall_fade_s")
	out["rows"] = repo.map3d_animation  # which clip a step, a halt and a fall play (Map3DAnimator.pick)
	out.merge(Map3DImpact.tune_of(repo))
	out["near_m"] = repo.bal("map3d_impact_near_m")
	out["at_h"] = repo.bal("map3d_impact_at_h")
	for key: String in ["depth_h", "space_h", "push_h", "settle_h", "settle_passes", "pass_rate", "turn_deg", "side_h", "cross", "spread_h", "pair_h", "press_h", "skin_m", "lane_margin_h", "line_clear_h", "charge_pace"]: out[key] = repo.bal("map3d_melee_" + key)
	return out


## Which figures fall for `code`'s `removed` slots (Map3DDuelFalls.plan over its duellists in `kept`).
func plan_falls(code: String, removed: Array, kept: Array) -> Array:
	return falls.plan(code, removed, kept, paired_slots(code))

## A body falls (Map3DDuelFalls.fall), from the duel slot it fought in if any; a
## man shot down outside a duel is struck by an arrow as he falls.
func fall(child: Map3DPiece, art: Dictionary, tune: Dictionary) -> void:
	var key := ""
	for p: Map3DDuelBout.Pair in _pairs.values():
		for f in p.figs:
			if is_same(f.child, child):
				key = f.key
	if falls.fall(child, art, tune, key) and key == "":
		volleys.pierce(child)

## Each battle's figures that can duel, in battle id order: under the scrum
## (`map3d_melee_scrum`) both ranks, else the front; only a unit in its `fight` phase (BattlePresentation.unit_phase).
static func gather(ctx: Map3DContext, game: Map3DGameView, pieces: Dictionary) -> Array[Map3DDuelPairing.Fight]:
	var by_id: Dictionary[int, Map3DDuelPairing.Fight] = {}
	var scrum_on := ctx.repo.bal("map3d_melee_scrum") > 0.0
	for code: String in pieces:
		var piece: Map3DPiece = pieces[code]
		if not piece.in_battle() or code.begins_with(Sighting.GHOST_CODE):
			continue
		var battle := BattleSystem.battle_of(game.state(), code)
		if battle.is_empty() or BattlePresentation.unit_phase(ctx.repo, game.state(), battle, code) != "fight":
			continue
		var id := int(battle.get("id", 0))  # a hand-built battle may carry none
		Map3DBattleGroups.line_at(piece, Map3DDuelScrum.line_back(ctx, game, battle, code))
		if not by_id.has(id):
			by_id[id] = Map3DDuelPairing.Fight.new()
			by_id[id].id = id
			by_id[id].rounds = int(battle["rounds"])
			by_id[id].scrum = scrum_on
		var fight := by_id[id]
		var attacks: bool = code in battle["att"]
		if attacks and (fight.across_code == "" or code < fight.across_code):
			var heading := WarFront.facing_vector(piece.battle.facing_deg)  # the attackers' front, whatever the pieces' order
			fight.across = Vector2(-heading.y, heading.x)
			fight.across_code = code
		var art: Dictionary = ctx.repo.army_art.get(piece.build.model, {})
		for group: Map3DPiece.Group in piece.battle.groups:
			var child := group.figure
			if (not scrum_on and group.role != "front") or child.build.anims.is_empty() \
					or not can_duel(child, art, child.build.anims[0]):
				continue
			var f := Map3DDuellist.new(code, group.slot)
			f.child = child
			f.anim = child.build.anims[0]
			f.piece = piece
			f.art = art
			f.xz = Map3DBattleGroups.stand_xz(ctx, piece, group)
			f.h = child.build.height_m * child.build.node.global_basis.get_scale().y
			fight.side("a" if attacks else "b").append(f)
	by_id.sort()
	return by_id.values()


## One frame of every duel; the codes whose pieces must be placed again (a figure stepped in or out).
func run(fights: Array[Map3DDuelPairing.Fight], delta: float, running: bool, tune: Dictionary) -> Array:
	var placed: Dictionary = {}
	_impacts.clear()
	var due := scrum.passes_due(fights, delta if running else 0.0, tune)
	var frame := Map3DDuelPairing.pair_up(fights, _pairs, scrum, due, tune)
	var wanted := frame.wanted
	var waiting := frame.waiting
	for key: String in _pairs.keys():
		if not wanted.has(key):
			for f in _pairs[key].figs:
				if waiting.has(f.key) and is_instance_valid(f.anim) and f.anim.has_meta("duel"):
					if f.scrum >= 0: Map3DDuelMelee.reach(f.child, Vector2.ZERO)  # in the scrum it steps back off its reach to its point and waits
					else: Map3DDuelMelee.unstep(f)  # its partner gone: it steps back and waits
					placed[f.code] = true
				elif Map3DDuelPace.release(f):
					placed[f.code] = true
					_stepping.append(f)
			_pairs.erase(key)
	var kept := func(f: Map3DDuellist) -> bool:  # by its figure, not its key (a fall swap gives it another row)
		return waiting.values().any(func(w: Map3DDuellist) -> bool: return is_same(w.anim, f.anim)) \
			or wanted.values().any(func(pair: Array) -> bool: return pair.any(func(g: Map3DDuellist) -> bool: return is_same(g.anim, f.anim)))
	for f: Map3DDuellist in _waiting.values():
		if not kept.call(f) and Map3DDuelPace.release(f):
			placed[f.code] = true
			_stepping.append(f)
	_waiting = waiting
	for f: Map3DDuellist in waiting.values():
		var was_stepping := _stepping.any(func(w: Map3DDuellist) -> bool: return is_same(w.anim, f.anim))
		if was_stepping or not f.anim.has_meta("duel"):
			_stepping = _stepping.filter(func(w: Map3DDuellist) -> bool: return not is_same(w.anim, f.anim))
			Map3DDuelPace.claim(f, tune)
		var foes: Array[Map3DDuellist] = frame.foes[f.key]
		if scrum.aim(f, foes, tune) if f.scrum >= 0 else Map3DDuelMelee.face(f, foes):
			placed[f.code] = true
		if not Map3DDuelPace.pace(f, delta, running, tune):  # it turns (or steps back) paced; standing, it keeps the clock
			f.anim.speed_scale = 1.0 if running else 0.0
	for key: String in wanted:
		var figs: Array[Map3DDuellist] = wanted[key]
		if not _pairs.has(key):
			# each pair opens after its own hashed guard, so a front never strikes in unison
			_pairs[key] = Map3DDuelBout.Pair.new(figs, -Map3DMarchLag.unit(key + "|open") * float(tune["open_max"]))
			for f in figs:
				Map3DDuelPace.claim(f, tune)
			Map3DDuelBout.begin(_pairs[key], key, tune)
		var pair := _pairs[key]
		for f in figs:  # a paired figure never walks back on its own
			_stepping = _stepping.filter(func(w: Map3DDuellist) -> bool: return not is_same(w.anim, f.anim))
		var was := pair.figs
		pair.figs = figs
		Map3DDuelMelee.follow(pair)
		if figs.any(func(f: Map3DDuellist) -> bool: return not f.anim.has_meta("duel")) \
				or not is_same(was[0].anim, figs[0].anim) or not is_same(was[1].anim, figs[1].anim):
			for f in figs:  # a figure built again, or another in its row (a fall): claimed, the turn restarted on it
				Map3DDuelPace.claim(f, tune)
			pair.t = 0.0
			pair.hold = 0.0
			Map3DDuelBout.begin(pair, key, tune)
		falls.wait_for_bodies(figs, tune)
		if scrum.aim_pair(figs, tune) if figs[0].scrum >= 0 else Map3DDuelPace.aim(figs, tune):
			placed[figs[0].code] = true
			placed[figs[1].code] = true
	for key: String in _pairs:
		for code: String in Map3DDuelBout.advance(_pairs[key], key, delta, running, tune, _impacts, bursts, sound.swings):
			placed[code] = true
	for f: Map3DDuellist in _stepping.duplicate():
		if not is_instance_valid(f.anim):
			_stepping.erase(f)  # freed with its piece
		elif not Map3DDuelPace.pace(f, delta, running, tune):
			_stepping.erase(f)
			f.child.figure.steps.has_paced_at = false  # what it walks off the duel is not `Map3DDuelPace.pace`'s
			Map3DDuelPace.hand_back(f.anim, f.piece, f.key, tune)
	falls.fade(delta, running, tune)
	scrum.keep(fights.map(func(fight: Map3DDuelPairing.Fight) -> int: return fight.id))
	return placed.keys()


## Whether a figure can duel, worked out once per AnimationPlayer and kept on its group child.
static func can_duel(child: Map3DPiece, art: Dictionary, anim: AnimationPlayer) -> bool:
	var fig := child.figure
	if fig.duels_for != anim.get_instance_id():
		fig.duels_for = anim.get_instance_id()
		fig.duels = Map3DDuel.duels(art, anim)
	return fig.duels
