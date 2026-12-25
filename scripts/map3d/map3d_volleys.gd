class_name Map3DVolleys
extends RefCounted
## The arrow rain (view-only, no kernel state written, no RNG draw): each archer figure of a unit
## the kernel has firing (BattleRanged) loops ATTACK, sped up `map3d_volley_rate` times, and
## looses ONE arrow as that clip crosses its release share (`army_art.csv` `contact` ATTACK),
## arcing to a hashed point among the nearest foe piece's figures of its battle; it sticks in the
## ground `map3d_volley_stick_s`, then fades. Every live arrow is one instance of the authored
## MultiMesh (`GameArt.ARROW_VOLLEY`; its mesh tip at the origin, the shaft along +Z, one figure
## height long). Run from Map3DDuelDriver.step in real seconds while the clock runs; paused, they
## stand. A landed arrow, by the hashed share `map3d_volley_hit`, makes the target figure nearest
## its point (within `map3d_volley_hit_h` heights) play one of its arm's `duel` HIT clips once, at
## most once per `map3d_volley_hit_cool_s`; then it is handed back. Such a HITTING arrow flies at the
## struck figure's chest and stays IN him (Map3DArrow), at most `map3d_volley_body_max` in one man; a
## man shot down (`pierce`: a fall outside a duel while his unit is under fire) is struck by one as he
## falls. Losses still come only from the kernel. Each release and each landing is told in `sounds`
## and heard at its point (Map3DUnitSound.play_points).


## An archer figure that has the clip of its shot this frame.
class Shot:
	var key := ""  ## code:slot
	var share := -1.0  ## how much of its clip has played; below 0: it looses nothing now
	var release := 0.0  ## the share at which the arrow leaves
	var from := Vector3.ZERO  ## the bow
	var h := 0.0  ## the figure's drawn height
	var targets: Array[Map3DArrow.Target] = []  ## the foe's figures it may strike


## A figure playing an arrow's HIT.
class Struck:
	var left_s := 0.0  ## of the clip
	var piece: Map3DPiece  ## whose action it takes again

	func _init(p_left_s: float, p_piece: Map3DPiece) -> void:
		left_s = p_left_s
		piece = p_piece


var _was: Dictionary = {}  ## figure key -> its clip share last frame
var _n: Dictionary = {}  ## figure key -> its releases so far (the landing hash)
var _arrows: Array[Map3DArrow] = []  ## in flight and landed
var _claimed: Dictionary = {}  ## AnimationPlayer -> its piece: figures this layer plays ATTACK on
var _hits: Dictionary = {}  ## AnimationPlayer -> Struck: figures playing an arrow's HIT
var _cool: Dictionary = {}  ## AnimationPlayer -> seconds before it can be hit again
var _firing: Dictionary = {}  ## "code|day" -> whether the kernel has it firing that day
var _under_fire: Dictionary = {}  ## figure node -> true: the foes' figures some unit shot at last frame
var _pierce: Array[Map3DPiece] = []  ## group children shot down, each struck by an arrow on the next `run`
var sounds: Array[Map3DUnitSound.PointSound] = []  ## this frame's bow shots and arrow landings (drained by `step`)
var sound := Map3DUnitSound.new()  ## their one-shots, sounded at their points from `step`
var node: MultiMeshInstance3D  ## the drawn arrows; made by Map3DDuelDriver.step (none in a bare run)
var __tune: Map3DVolleyTune  ## `__tune_repo`'s, read once
var __tune_repo: DataRepository


## This frame's archer figures. A unit fires when the KERNEL
## says it does (`BattleRanged.fires`, asked once a day): its
## standing figures are claimed (the `duel` meta, so the piece's action leaves
## them be) and loop their ATTACK, each from its hashed phase, or all from one where the unit's
## tactic is the volley, so a bow never looses
## without an arrow. Otherwise, or a figure walking, the figure is handed back its
## piece's action.
## Arrows are drawn only within `near_m` of the camera.
func shots_of(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, tune: Map3DVolleyTune, running: bool) -> Array[Shot]:
	var out: Array[Shot] = []
	var eye: Variant = cam.camera.global_position if cam.camera != null else null
	var day := game.state().absolute_day()
	var held: Dictionary = {}
	_under_fire = {}
	for code: String in pieces:
		var piece: Map3DPiece = pieces[code]
		if not piece.in_battle() or code.begins_with(Sighting.GHOST_CODE):
			continue
		var share_at := float(ctx.repo.figure_art(piece.build.model).contact.get("ATTACK", -1.0))
		if share_at < 0.0:
			continue
		var battle := BattleSystem.battle_of(game.state(), code)
		if battle == null or not _fires(ctx, game, battle, code, day):
			continue  # it does not shoot: its piece's own action
		var root := piece.build.node
		var near: bool = root.is_visible_in_tree() and (eye == null or (eye as Vector3).distance_to(root.global_position) <= tune.near_m)
		var targets := _targets(pieces, battle.def.units if code in battle.att.units else battle.att.units, root.global_position, ctx.repo,
			tune.clips.action(Map3DSituations.ARROW_STRUCK))
		for target in targets:
			_under_fire[target.node] = true
		for group: Map3DPiece.Group in piece.battle.groups:
			var child := group.figure
			var anims: Array = child.build.anims
			if anims.is_empty() or not is_instance_valid(anims[0]):
				continue
			var anim: AnimationPlayer = anims[0]
			var key := "%s:%d" % [code, group.slot]
			var mine := _claimed.has(anim)
			if _hits.has(anim):
				held[anim] = mine
				continue  # struck: its HIT plays out first
			if anim.has_meta("fallen") or (anim.has_meta("duel") and not mine) or child.figure.walking:
				continue  # a body, a duellist, a figure walking in
			var row := tune.clips.row(Map3DSituations.VOLLEY_LOOSE)
			var clip := Map3DAnimator.clip_named(anim, row.action)
			if row.action == "" or clip == "":
				continue
			held[anim] = true
			if not mine:
				_claimed[anim] = piece
				anim.set_meta("duel", true)
				Map3DClipChain.stop(anim)
			if anim.current_animation != clip:
				var together: String = code if BattleTacticUse.of(battle, code) == "volley" else key
				Map3DAnimator.play_from(anim, clip, row.blend_s, Map3DMarchLag.unit("%s|volley" % together))
			anim.speed_scale = tune.rate if running else 0.0  # a quicker shot, not more arrows
			var shot := Shot.new()
			shot.key = key
			shot.release = share_at
			shot.targets = targets
			if near:
				var fig := child.build.node
				shot.h = child.build.height_m * fig.global_basis.get_scale().y
				shot.share = anim.current_animation_position / maxf(anim.current_animation_length, 0.001)
				shot.from = fig.global_position + Vector3.UP * shot.h * tune.from_h
			out.append(shot)
	for anim: Variant in _claimed.keys():
		if not held.get(anim, false) and not _hits.has(anim):
			_hand_back(anim, _claimed[anim], tune.clips)
	return out


## Whether `code` fires today, by the kernel's own word (cached for the day).
func _fires(ctx: Map3DContext, game: Map3DGameView, battle: Battle, code: String, day: int) -> bool:
	var k := "%s|%d" % [code, day]
	if not _firing.has(k):
		if _firing.size() > 256:
			_firing.clear()
		_firing[k] = BattleRanged.fires(ctx.repo, game.state(), battle, code)
	return _firing[k]


## A figure no longer firing takes its piece's action again (unless it fell meanwhile).
func _hand_back(anim: Variant, piece: Map3DPiece, clips: Map3DClipTune) -> void:
	_claimed.erase(anim)
	if not is_instance_valid(anim) or (anim as AnimationPlayer).has_meta("fallen"):
		return
	(anim as AnimationPlayer).remove_meta("duel")
	(anim as AnimationPlayer).speed_scale = 1.0
	var action := piece.clip.action
	Map3DAnimator.act([anim], action if action != "" else clips.action(Map3DSituations.FIGURE_RELEASED),
		clips.blend_s(Map3DSituations.FIGURE_RELEASED))


## The nearest drawn foe piece among `foes` to `at`: its figures. `struck` is the
## kind of clip they answer an arrow with (map3d_animation.csv's arrow_struck row).
static func _targets(pieces: Dictionary, foes: Array, at: Vector3, repo: DataRepository, struck: String) -> Array[Map3DArrow.Target]:
	var best: Map3DPiece = null
	var best_d := INF
	for foe: String in foes:
		var p: Map3DPiece = pieces.get(foe)
		if p == null or not p.in_battle() or not p.build.node.is_visible_in_tree():
			continue
		var d := p.build.node.global_position.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = p
	var out: Array[Map3DArrow.Target] = []
	if best == null:
		return out
	var clips: Array = repo.figure_art(best.build.model).duel.get(struck, [])
	for g: Map3DPiece.Group in best.battle.groups:
		var child := g.figure
		var fig := child.build.node
		if not is_instance_valid(fig):
			continue
		var target := Map3DArrow.Target.new()
		target.node = fig
		target.at = Vector2(fig.global_position.x, fig.global_position.z)
		target.h = child.build.height_m * fig.global_basis.get_scale().y
		target.piece = best
		target.clips = clips
		if not clips.is_empty() and not child.build.anims.is_empty():  # one walking in too: its pace leaves a `duel` figure be
			target.anim = child.build.anims[0]
		out.append(target)
	return out


## Whether nobody shoots, nobody is struck and no arrow is drawn.
func idle() -> bool:
	return is_instance_valid(node) and _arrows.is_empty() and _claimed.is_empty() and _hits.is_empty() and _cool.is_empty() \
		and _pierce.is_empty() and _was.is_empty() and _under_fire.is_empty() and sounds.is_empty()


## One frame from Map3DDuelDriver.step: the MultiMesh made on first use beside the pieces, then fly and draw.
func step(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, delta: float) -> void:
	make_node(pieces)
	if not is_same(ctx.repo, __tune_repo):
		__tune_repo = ctx.repo
		__tune = Map3DVolleyTune.of(ctx.repo)
	var running := game.clock_speed() > 0
	var shots := shots_of(ctx, cam, game, pieces, __tune, running)
	run(shots, delta, running, __tune, ctx.height_at)
	if is_instance_valid(node):
		write(node.multimesh, __tune)
		sound.play_points(ctx.repo, cam.camera, node, sounds)
	sounds.clear()


## The arrows' node, made once, beside the pieces.
func make_node(pieces: Dictionary) -> void:
	if node != null or pieces.is_empty():
		return
	var first: Variant = (pieces.values()[0] as Map3DPiece).build.node
	var scene := load(GameArt.ARROW_VOLLEY) as PackedScene if ResourceLoader.exists(GameArt.ARROW_VOLLEY) else null
	if scene != null and is_instance_valid(first) and (first as Node3D).get_parent() is Node3D:
		node = scene.instantiate() as MultiMeshInstance3D
		node.multimesh = node.multimesh.duplicate()  # its own instances
		node.top_level = true  # the arrows are written in world space
		(first as Node3D).get_parent().add_child(node)


## One frame: release the arrows whose clip crossed its share, fly, stick, fade.
## `ground` (Callable Vector2 -> float) is the terrain height.
func run(shots: Array[Shot], delta: float, running: bool, tune: Map3DVolleyTune, ground: Callable) -> void:
	for anim: Variant in _hits.keys():
		if is_instance_valid(anim):
			(anim as AnimationPlayer).speed_scale = 1.0 if running else 0.0
	if not running:
		return
	_tick_hits(delta, tune)
	for child in _pierce:
		_strike_down(child, tune)
	_pierce.clear()
	var seen: Dictionary = {}
	for shot in shots:
		seen[shot.key] = true
		var was := float(_was.get(shot.key, -1.0))
		_was[shot.key] = shot.share
		if shot.share < 0.0 or was < 0.0 or not Map3DVolley.released(was, shot.share, shot.release) \
				or shot.targets.is_empty() or _arrows.size() >= tune.arrows_max:
			continue
		var n := int(_n.get(shot.key, 0))
		_n[shot.key] = n + 1
		_arrows.append(_loose(shot, n, tune, ground))
		sounds.append(Map3DUnitSound.PointSound.new("SHOT", shot.from))
	for key: String in _was.keys():
		if not seen.has(key):
			_was.erase(key)  # a figure gone: its arrows fly on, its next clip starts afresh
	for arrow in _arrows:
		if not arrow.fly(delta):
			continue
		sounds.append(Map3DUnitSound.PointSound.new("ARROW", arrow.to))
		if arrow.hit_clip != "":
			_strike(arrow.target, arrow.hit_clip, tune)
		if arrow.in_body and arrow.stand_in_target(tune):
			_thin_out(arrow.target.node, tune)
	_arrows = _arrows.filter(func(arrow: Map3DArrow) -> bool: return not arrow.gone(tune))


## The `n`th arrow of `shot`: at a man it strikes, else at a hashed point among the foe's figures.
static func _loose(shot: Shot, n: int, tune: Map3DVolleyTune, ground: Callable) -> Map3DArrow:
	var land := Map3DVolley.landing(shot.key, n, shot.targets.map(func(target: Map3DArrow.Target) -> Vector2: return target.at),
		shot.h * tune.scatter_h)
	var key := "%s|%d" % [shot.key, n]
	var target := _hit_of(shot, land, key, tune)
	var in_body := target != null and is_instance_valid(target.node)
	var to := target.chest(tune) if in_body else Vector3(land.x, float(ground.call(land)), land.y)
	var arrow := Map3DArrow.new(shot.from, to, shot.h, tune)
	arrow.target = target
	arrow.in_body = in_body
	if target != null:
		arrow.hit_clip = String(target.clips[mini(int(Map3DMarchLag.unit(key + "|clip") * target.clips.size()), target.clips.size() - 1)])
	return arrow


func live() -> Array[Map3DArrow]: return _arrows


## The figure the arrow `key` of `shot` strikes as it lands at `land`, or null: by the hashed share
## `tune.hit.share`, the target nearest that point within reach.
static func _hit_of(shot: Shot, land: Vector2, key: String, tune: Map3DVolleyTune) -> Map3DArrow.Target:
	if Map3DMarchLag.unit(key + "|hit") >= tune.hit.share:
		return null
	var best: Map3DArrow.Target = null
	var best_d := shot.h * tune.hit.reach_h
	for target in shot.targets:
		var d := target.at.distance_to(land)
		if d <= best_d and target.anim != null:
			best_d = d
			best = target
	return best


## A landed arrow's struck figure plays one HIT, `hit_clip` (not a body, a duellist, one already
## struck or cooling); a figure this layer has shooting is taken back by `shots_of` after.
func _strike(target: Map3DArrow.Target, hit_clip: String, tune: Map3DVolleyTune) -> void:
	if not is_instance_valid(target.anim) or _hits.has(target.anim) or _cool.has(target.anim):
		return
	var player := target.anim
	if player.has_meta("fallen") or (player.has_meta("duel") and not _claimed.has(player)):
		return
	var clip := Map3DAnimator.clip_named(player, hit_clip)
	if clip == "":
		return
	player.set_meta("duel", true)
	Map3DClipChain.stop(player)
	Map3DAnimator.play(player, clip, tune.clips.blend_s(Map3DSituations.ARROW_STRUCK))
	player.speed_scale = 1.0
	_hits[player] = Struck.new(player.current_animation_length, target.piece)
	_cool[player] = tune.hit.cool_s


## Struck figures count down their HIT and their cooldown; done, one not shooting is handed back.
func _tick_hits(delta: float, tune: Map3DVolleyTune) -> void:
	for anim: Variant in _cool.keys():
		_cool[anim] = float(_cool[anim]) - delta
		if float(_cool[anim]) <= 0.0 or not is_instance_valid(anim):
			_cool.erase(anim)
	for anim: Variant in _hits.keys():
		var struck: Struck = _hits[anim]
		struck.left_s -= delta
		if struck.left_s > 0.0 and is_instance_valid(anim) and not (anim as AnimationPlayer).has_meta("fallen"):
			continue
		_hits.erase(anim)
		if not _claimed.has(anim):
			_hand_back(anim, struck.piece, tune.clips)


## At most `tune.hit.arrows_max` arrows stand in `figure`: the oldest past them are dropped.
func _thin_out(figure: Node3D, tune: Map3DVolleyTune) -> void:
	var his := _arrows.filter(func(arrow: Map3DArrow) -> bool: return arrow.stands_in(figure))
	for i: int in maxi(0, his.size() - tune.hit.arrows_max):
		his[i].dropped = true


## A man shot down (Map3DDuelDriver.fall, a body with no duel pair) is struck by an arrow as he
## falls, only while his unit is under fire (no arrow from nowhere in a melee).
func pierce(child: Map3DPiece) -> void:
	if is_instance_valid(child.build.node) and _under_fire.has(child.build.node):
		_pierce.append(child)


## Its arrow: flying in from `pierce.from_m` before him (the way his figure faces, +Z), only the last
## `pierce.drawn_s` of its flight drawn, into his chest.
func _strike_down(child: Map3DPiece, tune: Map3DVolleyTune) -> void:
	if not is_instance_valid(child.build.node) or _arrows.size() >= tune.arrows_max:
		return
	var target := Map3DArrow.Target.new()
	target.node = child.build.node
	target.h = child.build.height_m * target.node.global_basis.get_scale().y
	var to := target.chest(tune)
	var ahead := Vector3(target.node.global_basis.z.x, 0.0, target.node.global_basis.z.z).normalized()
	var arrow := Map3DArrow.new(to + ahead * tune.pierce.from_m, to, target.h, tune)
	arrow.t = maxf(0.0, arrow.flight_s - tune.pierce.drawn_s)
	arrow.target = target
	arrow.in_body = true
	_arrows.append(arrow)


func write(mm: MultiMesh, tune: Map3DVolleyTune) -> void:
	if mm.instance_count < tune.arrows_max:
		mm.instance_count = tune.arrows_max
	mm.visible_instance_count = _arrows.size()
	for i: int in _arrows.size():
		mm.set_instance_transform(i, _arrows[i].pose(tune))
		if mm.use_colors:
			mm.set_instance_color(i, Color(1, 1, 1, _arrows[i].alpha(tune)))
