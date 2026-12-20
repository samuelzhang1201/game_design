class_name Map3DVolleys
extends RefCounted
## The arrow rain (spec 2026-11-28-archer-arrow-rain-design.md; view-only, no
## kernel state written, no RNG draw): each archer figure of a unit the kernel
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
## is handed back. Such a HITTING arrow flies at the struck figure's chest (`body_h`) and
## stays IN him, pinned to his nearest spine bone so it moves and falls with him, `body_stick_s`
## (at most `body_max` in one man); a man shot down (`pierce`: a fall owed with no duellist while
## his unit is under fire, Map3DFall.rear_fall) is struck by one as he falls (spec
## 2026-12-03-ranged-duel-at-range-design.md R3). Losses still come only from the kernel. Each release and each
## landing is told in `sounds` and heard at its point (Map3DUnitSound.play_points).

var _was: Dictionary = {}  ## figure key -> its clip share last frame
var _n: Dictionary = {}  ## figure key -> its releases so far (the landing hash)
var _arrows: Array = []  ## {from, to, t, flight_s, apex, h, stuck_t}
var _claimed: Dictionary = {}  ## AnimationPlayer -> its piece: figures this layer plays ATTACK on
var _hits: Dictionary = {}  ## AnimationPlayer -> {left, piece}: figures playing an arrow's HIT
var _cool: Dictionary = {}  ## AnimationPlayer -> seconds before it can be hit again
var _firing: Dictionary = {}  ## "code|day" -> whether the kernel has it firing that day
var _under_fire: Dictionary = {}  ## figure node -> true: the foes' figures some unit shot at last frame
var _pierce: Array = []  ## group children shot down, each struck by an arrow on the next `run`
var sounds: Array = []  ## this frame's bow shots and arrow landings, [{kind SHOT|ARROW, at}] (drained by `step`)
var sound := Map3DUnitSound.new()  ## their one-shots, sounded at their points from `step`
var node: MultiMeshInstance3D  ## the drawn arrows; made by Map3DDuelDriver.step (none in a bare run)


static func tune_of(repo: DataRepository) -> Dictionary:
	var out := {}
	for key: String in ["near_m", "from_h", "speed_m", "min_s", "max_s", "apex", "scatter_h", "sink_h", "stick_s", "fade_s", "max", "rate", "hit", "hit_h", "hit_cool_s",
			"body_h", "body_sink_h", "body_stick_s", "body_max", "pierce_m", "pierce_s"]:
		out[key] = repo.bal("map3d_volley_" + key)
	out["rows"] = repo.map3d_animation  # loosing, aiming and a struck figure's clip (Map3DAnimator.pick)
	return out


## This frame's archer figures: [{key, share, release, from, h, targets}];
## `share` -1 when the figure looses nothing now. A unit fires when the KERNEL
## says it does (`BattleRanged.counts` `firing` > 0, worked out once a day): its
## standing figures are claimed (the `duel` meta, so the piece's action leaves
## them be) and loop their ATTACK, each from its hashed phase. A unit whose piece
## is told to fight (ATTACK) while the kernel has it not firing holds its aim
## (GARRISON) instead, so a bow never looses without an arrow. Otherwise, or a
## figure walking, the figure is handed back its piece's action.
## Arrows are drawn only within `near_m` of the camera.
func shots_of(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, tune: Dictionary, running: bool) -> Array:
	var out: Array = []
	var eye: Variant = cam.camera.global_position if cam.camera != null else null
	var day := game.state().absolute_day()
	var held: Dictionary = {}
	_under_fire = {}
	for code: String in pieces:
		var piece: Dictionary = pieces[code]
		if piece.get("layout", "") != "physical_groups" or code.begins_with(Sighting.GHOST_CODE):
			continue
		var share_at := float(Map3DDuel.contact_of(ctx.repo.army_art.get(String(piece.get("model", "")), {})).get("ATTACK", -1.0))
		if share_at < 0.0:
			continue
		var battle := BattleSystem.battle_of(game.state(), code)
		if battle.is_empty() or BattlePresentation.unit_phase(ctx.repo, game.state(), battle, code) != "fight":
			continue
		var fires := _fires(ctx, game, battle, code, day)
		if not fires and String(piece.get("action", "")) != "ATTACK":
			continue  # neither shooting nor told to fight: its piece's own action
		var root: Node3D = piece["node"]
		var near: bool = root.is_visible_in_tree() and (eye == null or (eye as Vector3).distance_to(root.global_position) <= float(tune["near_m"]))
		var foe := _targets(pieces, battle["def"] if code in battle["att"] else battle["att"], root.global_position, ctx.repo.army_art,
			String(Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.ARROW_STRUCK).get("action", "")))
		if fires:
			for f: Dictionary in foe["figs"]:
				_under_fire[f["node"]] = true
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
			# firing: loose; told to fight but the kernel has it not firing: hold the aim (no empty release)
			var row := Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.volley(fires))
			var clip := Map3DAnimator.clip_named(anim, String(row.get("action", "")))
			if row.is_empty() or clip == "":
				continue
			held[anim] = true
			if not mine:
				_claimed[anim] = piece
				anim.set_meta("duel", true)
				Map3DClipChain.stop(anim)
			if anim.current_animation != clip:
				Map3DAnimator.play_from(anim, clip, float(row["blend_s"]), Map3DMarchLag.unit("%s|volley" % key))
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
			_hand_back(anim, _claimed[anim], tune.get("rows", {}))
	return out


## Whether `code` fires today, by the kernel's own count (cached for the day).
func _fires(ctx: Map3DContext, game: Map3DGameView, battle: Dictionary, code: String, day: int) -> bool:
	var k := "%s|%d" % [code, day]
	if not _firing.has(k):
		if _firing.size() > 256:
			_firing.clear()
		_firing[k] = int(BattleRanged.counts(ctx.repo, game.state(), battle, code).get("firing", 0)) > 0
	return _firing[k]


## A figure no longer firing takes its piece's action again (unless it fell meanwhile).
func _hand_back(anim: Variant, piece: Dictionary, rows: Dictionary) -> void:
	_claimed.erase(anim)
	if not is_instance_valid(anim) or (anim as AnimationPlayer).has_meta("fallen"):
		return
	(anim as AnimationPlayer).remove_meta("duel")
	(anim as AnimationPlayer).speed_scale = 1.0
	var released := Map3DAnimator.row_of(rows, Map3DSituations.FIGURE_RELEASED)
	var action := String(piece.get("action", ""))
	Map3DAnimator.act([anim], action if action != "" else String(released.get("action", "")), float(released.get("blend_s", 0.0)))


## The nearest drawn foe piece among `foes` to `at`: {at: where its figures are drawn now,
## figs: the same figures, {anim, piece, clips (its arm's `duel` clips for the `arrow_struck` row: HIT), node, h (its height)}}.
static func _targets(pieces: Dictionary, foes: Array, at: Vector3, arts: Dictionary, struck: String) -> Dictionary:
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
	var clips: Array = Map3DClipChain.of_column(arts.get(String(best.get("model", "")), {}), "duel").get(struck, [])
	for g: Dictionary in best["groups"]:
		var child: Dictionary = g["piece"]
		var fig: Variant = child.get("node")
		if not is_instance_valid(fig):
			continue
		var at_xz := (fig as Node3D).global_position
		out["at"].append(Vector2(at_xz.x, at_xz.z))  # where it is drawn now (a walking-in foe too)
		var anims: Array = child.get("anims", [])
		var ok: bool = not clips.is_empty() and not anims.is_empty()  # one walking in too: its pace leaves a `duel` figure be
		out["figs"].append({"anim": anims[0] if ok else null, "piece": best, "clips": clips, "node": fig,
			"h": float(child.get("height_m", 0.0)) * (fig as Node3D).global_basis.get_scale().y})
	return out


## One frame from Map3DDuelDriver.step: the MultiMesh made on first use beside the pieces, then fly and draw.
func step(ctx: Map3DContext, cam: Map3DCameraView, game: Map3DGameView, pieces: Dictionary, delta: float) -> void:
	if node == null and not pieces.is_empty():
		var first: Variant = (pieces.values()[0] as Dictionary).get("node")
		var scene := load(GameArt.ARROW_VOLLEY) as PackedScene if ResourceLoader.exists(GameArt.ARROW_VOLLEY) else null
		if scene != null and is_instance_valid(first) and (first as Node3D).get_parent() is Node3D:
			node = scene.instantiate() as MultiMeshInstance3D
			node.multimesh = node.multimesh.duplicate()  # its own instances
			node.top_level = true  # the arrows are written in world space
			(first as Node3D).get_parent().add_child(node)
	var tune := Map3DVolleys.tune_of(ctx.repo)
	var running := game.clock_speed() > 0
	var shots := shots_of(ctx, cam, game, pieces, tune, running)
	run(shots, delta, running, tune, ctx.height_at)
	if is_instance_valid(node):
		write(node.multimesh, tune)
		sound.play_points(ctx.repo, cam.camera, node, sounds)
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
	for child: Dictionary in _pierce:
		_strike_down(child, tune)
	_pierce.clear()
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
		var hit: Variant = _hit_of(shot, land, h, "%s|%d" % [key, n], tune)
		var body: bool = hit != null and is_instance_valid((hit as Dictionary).get("node"))
		if body:  # it flies into him, not the ground at his feet
			to = _chest(hit["node"], float(hit["h"]), tune)
		var dist := Vector2(from.x, from.z).distance_to(Vector2(to.x, to.z))
		sounds.append({"kind": "SHOT", "at": from})
		_arrows.append({"from": from, "to": to, "t": 0.0, "flight_s": Map3DVolley.flight_s(dist, tune),
			"apex": dist * float(tune["apex"]), "h": h, "stuck_t": -1.0, "hit": hit, "body": body})
	for key: String in _was.keys():
		if not seen.has(key):
			_was.erase(key)  # a figure gone: its arrows fly on, its next clip starts afresh
	for a: Dictionary in _arrows:
		a["t"] = float(a["t"]) + delta
		if float(a["t"]) >= float(a["flight_s"]):
			var landing := float(a["stuck_t"]) < 0.0
			a["stuck_t"] = float(a["t"]) - float(a["flight_s"])
			if landing:
				sounds.append({"kind": "ARROW", "at": a["to"]})
				if a.get("hit") != null:
					_strike(a["hit"], tune)
				if a.get("body", false):
					_pin(a, tune)
	_arrows = _arrows.filter(func(a: Dictionary) -> bool:
		if a.get("body", false) and float(a["stuck_t"]) >= 0.0 and (a.get("drop", false) or not is_instance_valid(a.get("on"))):
			return false  # dropped for a newer one in him, or gone with his figure
		return float(a["stuck_t"]) < _stick_s(a, tune) + float(tune["fade_s"]))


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
	var row := Map3DAnimator.row_of(tune.get("rows", {}), Map3DSituations.ARROW_STRUCK)
	var clip := Map3DAnimator.clip_named(player, String(clips[mini(int(float(f["pick"]) * clips.size()), clips.size() - 1)]))
	if clip == "" or row.is_empty():
		return
	player.set_meta("duel", true)
	Map3DClipChain.stop(player)
	Map3DAnimator.play(player, clip, float(row["blend_s"]))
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
			_hand_back(anim, h["piece"], tune.get("rows", {}))


## The arrow's tip and its shaft's way at its age; stuck, its tip `sink_h` heights into the ground
## (`body_sink_h` into a man, then carried by the bone it is pinned to).
static func pose(a: Dictionary, tune: Dictionary) -> Transform3D:
	if a.has("local"):
		return _anchor(a) * (a["local"] as Transform3D) if is_instance_valid(a.get("on")) else Transform3D(Basis().scaled(Vector3.ZERO), a["to"])
	var s := clampf(float(a["t"]) / float(a["flight_s"]), 0.0, 1.0)
	var way := Map3DVolley.heading(a["from"], a["to"], s, float(a["apex"]))
	var tip := Map3DVolley.at(a["from"], a["to"], s, float(a["apex"]))
	if float(a["stuck_t"]) >= 0.0:
		tip += way * float(a["h"]) * float(tune["body_sink_h"] if a.get("body", false) else tune["sink_h"])
	var up := Vector3.UP if absf(way.y) < 0.99 else Vector3.FORWARD
	return Transform3D(Basis.looking_at(way, up).scaled_local(Vector3.ONE * float(a["h"])), tip)


## Instance alpha: whole until `stick_s` in the ground (`body_stick_s` in a man), then fading over `fade_s`.
static func alpha(a: Dictionary, tune: Dictionary) -> float:
	var stuck := float(a["stuck_t"])
	var stick := _stick_s(a, tune)
	return 1.0 if stuck < stick else clampf(1.0 - (stuck - stick) / maxf(float(tune["fade_s"]), 0.001), 0.0, 1.0)


static func _stick_s(a: Dictionary, tune: Dictionary) -> float:
	return float(tune["body_stick_s"] if a.get("body", false) else tune["stick_s"])


## Where an arrow strikes a figure: `body_h` of its height `h` over its stand.
static func _chest(fig: Node3D, h: float, tune: Dictionary) -> Vector3:
	return fig.global_position + Vector3.UP * h * float(tune["body_h"])


## The pinned arrow's anchor now: its bone on the figure's skeleton, else the figure itself.
static func _anchor(a: Dictionary) -> Transform3D:
	var on: Node3D = a["on"]
	var bone := int(a["bone"])
	return on.global_transform * (on as Skeleton3D).get_bone_global_pose(bone) if bone >= 0 else on.global_transform


## A landed arrow in a man is pinned where it struck, to his nearest spine bone (any bone when
## none is named so; a nearest bone outright could be the bow or the drawn arrow), so it moves and
## falls with him; the oldest past `body_max` in him is dropped.
func _pin(a: Dictionary, tune: Dictionary) -> void:
	var fig: Variant = (a["hit"] as Dictionary).get("node")
	if not is_instance_valid(fig):
		a["drop"] = true
		return
	var world := pose(a, tune)
	a["on"] = fig
	a["bone"] = -1
	var skels := (fig as Node).find_children("*", "Skeleton3D", true, false)
	if not skels.is_empty():
		var skel := skels[0] as Skeleton3D
		var best := INF
		for spine_only: bool in [true, false]:
			for b: int in skel.get_bone_count():
				if spine_only and not "spine" in skel.get_bone_name(b).to_lower():
					continue
				var d := (skel.global_transform * skel.get_bone_global_pose(b)).origin.distance_squared_to(world.origin)
				if d < best:
					best = d
					a["on"] = skel
					a["bone"] = b
			if int(a["bone"]) >= 0:
				break
	a["local"] = _anchor(a).affine_inverse() * world
	var mine: Array = _arrows.filter(func(o: Dictionary) -> bool:
		return o.has("local") and not o.get("drop", false) and is_same((o["hit"] as Dictionary).get("node"), fig))
	for i: int in maxi(0, mine.size() - int(tune["body_max"])):
		mine[i]["drop"] = true


## A man shot down (Map3DDuelDriver.fall, a body with no duel pair) is struck by an arrow as he
## falls, only while his unit is under fire (no arrow from nowhere in a melee).
func pierce(child: Dictionary) -> void:
	if is_instance_valid(child.get("node")) and _under_fire.has(child["node"]):
		_pierce.append(child)


## Its arrow: flying in from `pierce_m` before him (the way his figure faces, +Z), only the last
## `pierce_s` of its flight drawn, into his chest.
func _strike_down(child: Dictionary, tune: Dictionary) -> void:
	var fig: Variant = child.get("node")
	if not is_instance_valid(fig) or _arrows.size() >= int(tune["max"]):
		return
	var node := fig as Node3D
	var h := float(child.get("height_m", 1.0)) * node.global_basis.get_scale().y
	var to := _chest(node, h, tune)
	var ahead := Vector3(node.global_basis.z.x, 0.0, node.global_basis.z.z).normalized()
	var dist := float(tune["pierce_m"])
	var flight := Map3DVolley.flight_s(dist, tune)
	_arrows.append({"from": to + ahead * dist, "to": to, "t": maxf(0.0, flight - float(tune["pierce_s"])),
		"flight_s": flight, "apex": dist * float(tune["apex"]), "h": h, "stuck_t": -1.0,
		"hit": {"node": node, "h": h, "anim": null}, "body": true})


func write(mm: MultiMesh, tune: Dictionary) -> void:
	if mm.instance_count < int(tune["max"]):
		mm.instance_count = int(tune["max"])
	mm.visible_instance_count = _arrows.size()
	for i: int in _arrows.size():
		mm.set_instance_transform(i, pose(_arrows[i], tune))
		if mm.use_colors:
			mm.set_instance_color(i, Color(1, 1, 1, alpha(_arrows[i], tune)))
