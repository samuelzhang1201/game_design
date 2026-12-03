class_name Map3DVolleys
extends RefCounted
## The arrow rain (spec 2026-11-28-archer-arrow-rain-design.md; view-only, no
## engine state written, no RNG draw): each archer figure of a unit the engine
## has firing (BattleRanged) loops ATTACK, sped up `map3d_volley_rate` times, and looses
## ONE arrow as that clip crosses its release share (`army_art.csv` `contact` ATTACK), arcing to a
## hashed point among the nearest foe piece's figures of its battle; it sticks
## in the ground `map3d_volley_stick_s`, then fades. Every live arrow is one
## instance of the authored MultiMesh (`GameArt.ARROW_VOLLEY`; its mesh tip at
## the origin, the shaft along +Z, one figure height long). Run from
## Map3DDuelDriver.step in real seconds while the clock runs; paused, they stand.
## A landed arrow, by the hashed share `map3d_volley_hit`, makes the target figure
## nearest its point (within `map3d_volley_hit_h` heights) play one of its arm's
## `duel` HIT clips once, at most once per `map3d_volley_hit_cool_s`; then it
## is handed back. Losses still come only from the engine. Each release and each
## landing is told in `sounds` and heard at its point (Map3DUnitSound.play_points).

var _was: Dictionary = {}  ## figure key -> its clip share last frame
var _n: Dictionary = {}  ## figure key -> its releases so far (the landing hash)
var _arrows: Array = []  ## {from, to, t, flight_s, apex, h, stuck_t}
var _claimed: Dictionary = {}  ## AnimationPlayer -> its piece: figures this layer plays ATTACK on
var _hits: Dictionary = {}  ## AnimationPlayer -> {left, piece}: figures playing an arrow's HIT
var _cool: Dictionary = {}  ## AnimationPlayer -> seconds before it can be hit again
var _firing: Dictionary = {}  ## "code|day" -> whether the engine has it firing that day
var sounds: Array = []  ## this frame's bow shots and arrow landings, [{kind SHOT|ARROW, at}] (drained by `step`)
var sound := Map3DUnitSound.new()  ## their one-shots, sounded at their points from `step`
var node: MultiMeshInstance3D  ## the drawn arrows; made by Map3DDuelDriver.step (none in a bare run)


static func tune_of(repo: DataRepository) -> Dictionary:
	var out := {}
	for key: String in ["near_m", "from_h", "speed_m", "min_s", "max_s", "apex", "scatter_h", "sink_h", "stick_s", "fade_s", "max", "rate", "hit", "hit_h", "hit_cool_s"]:
		out[key] = repo.bal("map3d_volley_" + key)
	return out


## This frame's archer figures: [{key, share, release, from, h, targets}];
## `share` -1 when the figure looses nothing now. A unit fires when the ENGINE
## says it does (`BattleRanged.counts` `firing` > 0, worked out once a day): its
## standing figures are claimed (the `duel` meta, so the piece's action leaves
## them be) and loop their ATTACK, each from its hashed phase. A unit whose piece
## is told to fight (ATTACK) while the engine has it not firing holds its aim
## (GARRISON) instead, so a bow never looses without an arrow. Otherwise, or a
## figure walking, the figure is handed back its piece's action.
## Arrows are drawn only within `near_m` of the camera.
func shots_of(ctx: Map3DContext, pieces: Dictionary, tune: Dictionary, running: bool) -> Array:
	var out: Array = []
	var eye: Variant = ctx.camera.global_position if ctx.camera != null else null
	var day := ctx.state().absolute_day()
	var held: Dictionary = {}
	for code: String in pieces:
		var piece: Dictionary = pieces[code]
		if piece.get("layout", "") != "physical_groups" or code.begins_with(Sighting.GHOST_CODE):
			continue
		var share_at := float(Map3DDuel.contact_of(ctx.repo.army_art.get(String(piece.get("model", "")), {})).get("ATTACK", -1.0))
		if share_at < 0.0:
			continue
		var battle := BattleSystem.battle_of(ctx.state(), code)
		if battle.is_empty() or BattlePresentation.unit_phase(ctx.repo, ctx.state(), battle, code) != "fight":
			continue
		var fires := _fires(ctx, battle, code, day)
		if not fires and String(piece.get("action", "")) != "ATTACK":
			continue  # neither shooting nor told to fight: its piece's own action
		var root: Node3D = piece["node"]
		var near: bool = root.is_visible_in_tree() and (eye == null or (eye as Vector3).distance_to(root.global_position) <= float(tune["near_m"]))
		var foe := _targets(pieces, battle["def"] if code in battle["att"] else battle["att"], root.global_position, ctx.repo.army_art)
		for group: Dictionary in piece["groups"]:
			var child: Dictionary = group["piece"]
			var anims: Array = child["anims"]
			if anims.is_empty() or not is_instance_valid(anims[0]):
				continue
			var anim: AnimationPlayer = anims[0]
			var key := "%s:%d" % [code, int(group["slot"])]
			var mine := _claimed.has(anim)
			if _hits.has(anim):
				held[anim] = mine
				continue  # struck: its HIT plays out first
			if anim.has_meta("fallen") or (anim.has_meta("duel") and not mine) or child.get("walking", false):
				continue  # a body, a duellist, a figure walking in
			# firing: loose; told to fight but the engine has it not firing: hold the aim (no empty release)
			var clip := Map3DUnits.clip_named(anim, "ATTACK" if fires else "GARRISON")
			if clip == "":
				continue
			held[anim] = true
			if not mine:
				_claimed[anim] = piece
				anim.set_meta("duel", true)
				Map3DClipChain.stop(anim)
			if anim.current_animation != clip:
				anim.play(clip, 0.2)
				anim.seek(Map3DMarchLag.unit("%s|volley" % key) * anim.current_animation_length, true)
			anim.speed_scale = (float(tune["rate"]) if fires else 1.0) if running else 0.0  # a quicker shot, not more arrows
			var shot := {"key": key, "share": -1.0, "release": share_at, "targets": foe["at"], "figs": foe["figs"]}
			if fires and near:
				var fig: Node3D = child["node"]
				var h := float(child["height_m"]) * fig.global_basis.get_scale().y
				shot["share"] = anim.current_animation_position / maxf(anim.current_animation_length, 0.001)
				shot["h"] = h
				shot["from"] = fig.global_position + Vector3.UP * h * float(tune["from_h"])
			out.append(shot)
	for anim: Variant in _claimed.keys():
		if not held.get(anim, false) and not _hits.has(anim):
			_hand_back(anim, _claimed[anim])
	return out


## Whether `code` fires today, by the engine's own count (cached for the day).
func _fires(ctx: Map3DContext, battle: Dictionary, code: String, day: int) -> bool:
	var k := "%s|%d" % [code, day]
	if not _firing.has(k):
		if _firing.size() > 256:
			_firing.clear()
		_firing[k] = int(BattleRanged.counts(ctx.repo, ctx.state(), battle, code).get("firing", 0)) > 0
	return _firing[k]


## A figure no longer firing takes its piece's action again (unless it fell meanwhile).
func _hand_back(anim: Variant, piece: Dictionary) -> void:
	_claimed.erase(anim)
	if not is_instance_valid(anim) or (anim as AnimationPlayer).has_meta("fallen"):
		return
	(anim as AnimationPlayer).remove_meta("duel")
	(anim as AnimationPlayer).speed_scale = 1.0
	var action := String(piece.get("action", ""))
	Map3DUnitRig.play([anim], action if action != "" else "GARRISON", 0.2)


## The nearest drawn foe piece among `foes` to `at`: {at: where its figures are drawn now,
## figs: the same figures, {anim, piece, clips} (its arm's `duel` HIT clips)}.
static func _targets(pieces: Dictionary, foes: Array, at: Vector3, arts: Dictionary) -> Dictionary:
	var best := {}
	var best_d := INF
	for foe: String in foes:
		var p: Dictionary = pieces.get(foe, {})
		if p.get("layout", "") != "physical_groups" or not (p["node"] as Node3D).is_visible_in_tree():
			continue
		var d := (p["node"] as Node3D).global_position.distance_squared_to(at)
		if d < best_d:
			best_d = d
			best = p
	var out := {"at": [], "figs": []}
	if best.is_empty():
		return out
	var clips: Array = Map3DClipChain.of_column(arts.get(String(best.get("model", "")), {}), "duel").get("HIT", [])
	for g: Dictionary in best["groups"]:
		var child: Dictionary = g["piece"]
		var fig: Variant = child.get("node")
		if not is_instance_valid(fig):
			continue
		var at_xz := (fig as Node3D).global_position
		out["at"].append(Vector2(at_xz.x, at_xz.z))  # where it is drawn now (a walking-in foe too)
		var anims: Array = child.get("anims", [])
		var ok: bool = not clips.is_empty() and not anims.is_empty()  # one walking in too: its pace leaves a `duel` figure be
		out["figs"].append({"anim": anims[0] if ok else null, "piece": best, "clips": clips})
	return out


## One frame from Map3DDuelDriver.step: the MultiMesh made on first use beside the pieces, then fly and draw.
func step(ctx: Map3DContext, pieces: Dictionary, delta: float) -> void:
	if node == null and not pieces.is_empty():
		var first: Variant = (pieces.values()[0] as Dictionary).get("node")
		var scene := load(GameArt.ARROW_VOLLEY) as PackedScene if ResourceLoader.exists(GameArt.ARROW_VOLLEY) else null
		if scene != null and is_instance_valid(first) and (first as Node3D).get_parent() is Node3D:
			node = scene.instantiate() as MultiMeshInstance3D
			node.multimesh = node.multimesh.duplicate()  # its own instances
			node.top_level = true  # the arrows are written in world space
			(first as Node3D).get_parent().add_child(node)
	var tune := Map3DVolleys.tune_of(ctx.repo)
	var running := ctx.clock_speed() > 0
	var shots := shots_of(ctx, pieces, tune, running)
	run(shots, delta, running, tune, ctx.height_at)
	if is_instance_valid(node):
		write(node.multimesh, tune)
		sound.play_points(ctx.repo, ctx.camera, node, sounds)
	sounds.clear()


## One frame: release the arrows whose clip crossed its share, fly, stick, fade.
## `ground` (Callable Vector2 -> float) is the terrain height.
func run(shots: Array, delta: float, running: bool, tune: Dictionary, ground: Callable) -> void:
	for anim: Variant in _hits.keys():
		if is_instance_valid(anim):
			(anim as AnimationPlayer).speed_scale = 1.0 if running else 0.0
	if not running:
		return
	_tick_hits(delta, tune)
	var seen: Dictionary = {}
	for shot: Dictionary in shots:
		var key := String(shot["key"])
		seen[key] = true
		var share := float(shot["share"])
		var was := float(_was.get(key, -1.0))
		_was[key] = share
		if share < 0.0 or was < 0.0 or not Map3DVolley.released(was, share, float(shot["release"])) \
				or (shot["targets"] as Array).is_empty() or _arrows.size() >= int(tune["max"]):
			continue
		var n := int(_n.get(key, 0))
		_n[key] = n + 1
		var h := float(shot["h"])
		var land := Map3DVolley.landing(key, n, shot["targets"], h * float(tune["scatter_h"]))
		var from: Vector3 = shot["from"]
		var to := Vector3(land.x, float(ground.call(land)), land.y)
		var dist := Vector2(from.x, from.z).distance_to(land)
		sounds.append({"kind": "SHOT", "at": from})
		_arrows.append({"from": from, "to": to, "t": 0.0, "flight_s": Map3DVolley.flight_s(dist, tune),
			"apex": dist * float(tune["apex"]), "h": h, "stuck_t": -1.0,
			"hit": _hit_of(shot, land, h, "%s|%d" % [key, n], tune)})
	for key: String in _was.keys():
		if not seen.has(key):
			_was.erase(key)  # a figure gone: its arrows fly on, its next clip starts afresh
	var keep: Array = []
	for a: Dictionary in _arrows:
		a["t"] = float(a["t"]) + delta
		if float(a["t"]) >= float(a["flight_s"]):
			if float(a["stuck_t"]) < 0.0:
				sounds.append({"kind": "ARROW", "at": a["to"]})
				if a.get("hit") != null:
					_strike(a["hit"], tune)
			a["stuck_t"] = float(a["t"]) - float(a["flight_s"])
		if float(a["stuck_t"]) < float(tune["stick_s"]) + float(tune["fade_s"]):
			keep.append(a)
	_arrows = keep


func live() -> Array: return _arrows


## The figure this arrow strikes on landing ({anim, piece, clips}), or null: by the hashed
## share `hit`, the target figure nearest the landing point within `hit_h` heights.
static func _hit_of(shot: Dictionary, land: Vector2, h: float, key: String, tune: Dictionary) -> Variant:
	if Map3DMarchLag.unit(key + "|hit") >= float(tune["hit"]):
		return null
	var at: Array = shot["targets"]
	var figs: Array = shot.get("figs", [])
	var best: Variant = null
	var best_d := h * float(tune["hit_h"])
	for i: int in mini(at.size(), figs.size()):
		var d := (at[i] as Vector2).distance_to(land)
		if d <= best_d and figs[i]["anim"] != null:
			best_d = d
			best = figs[i]
	if best != null:
		best = (best as Dictionary).duplicate()
		best["pick"] = Map3DMarchLag.unit(key + "|clip")
	return best


## A landed arrow's struck figure plays one HIT (not a body, a duellist, one already
## struck or cooling); a figure this layer has shooting is taken back by `shots_of` after.
func _strike(f: Dictionary, tune: Dictionary) -> void:
	var anim: Variant = f["anim"]
	if not is_instance_valid(anim) or _hits.has(anim) or _cool.has(anim):
		return
	var player := anim as AnimationPlayer
	if player.has_meta("fallen") or (player.has_meta("duel") and not _claimed.has(player)):
		return
	var clips: Array = f["clips"]
	var clip := Map3DUnits.clip_named(player, String(clips[mini(int(float(f["pick"]) * clips.size()), clips.size() - 1)]))
	if clip == "":
		return
	player.set_meta("duel", true)
	Map3DClipChain.stop(player)
	player.play(clip, 0.1)
	player.speed_scale = 1.0
	_hits[player] = {"left": player.current_animation_length, "piece": f["piece"]}
	_cool[player] = float(tune["hit_cool_s"])


## Struck figures count down their HIT and their cooldown; done, one not shooting is handed back.
func _tick_hits(delta: float, tune: Dictionary) -> void:
	for anim: Variant in _cool.keys():
		_cool[anim] = float(_cool[anim]) - delta
		if float(_cool[anim]) <= 0.0 or not is_instance_valid(anim):
			_cool.erase(anim)
	for anim: Variant in _hits.keys():
		var h: Dictionary = _hits[anim]
		h["left"] = float(h["left"]) - delta
		if float(h["left"]) > 0.0 and is_instance_valid(anim) and not (anim as AnimationPlayer).has_meta("fallen"):
			continue
		_hits.erase(anim)
		if not _claimed.has(anim):
			_hand_back(anim, h["piece"])


## The arrow's tip and its shaft's way at its age; stuck, its tip `sink_h` heights into the ground.
static func pose(a: Dictionary, tune: Dictionary) -> Transform3D:
	var s := clampf(float(a["t"]) / float(a["flight_s"]), 0.0, 1.0)
	var way := Map3DVolley.heading(a["from"], a["to"], s, float(a["apex"]))
	var tip := Map3DVolley.at(a["from"], a["to"], s, float(a["apex"]))
	if float(a["stuck_t"]) >= 0.0:
		tip += way * float(a["h"]) * float(tune["sink_h"])
	var up := Vector3.UP if absf(way.y) < 0.99 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(way, up).scaled_local(Vector3.ONE * float(a["h"])), tip)


## Instance alpha: whole until `stick_s` in the ground, then fading over `fade_s`.
static func alpha(a: Dictionary, tune: Dictionary) -> float:
	var stuck := float(a["stuck_t"])
	return 1.0 if stuck < float(tune["stick_s"]) else clampf(1.0 - (stuck - float(tune["stick_s"])) / maxf(float(tune["fade_s"]), 0.001), 0.0, 1.0)


func write(mm: MultiMesh, tune: Dictionary) -> void:
	if mm.instance_count < int(tune["max"]):
		mm.instance_count = int(tune["max"])
	mm.visible_instance_count = _arrows.size()
	for i: int in _arrows.size():
		mm.set_instance_transform(i, pose(_arrows[i], tune))
		if mm.use_colors:
			mm.set_instance_color(i, Color(1, 1, 1, alpha(_arrows[i], tune)))
