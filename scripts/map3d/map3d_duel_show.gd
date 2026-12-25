class_name Map3DDuelShow
extends Node3D
## The champions' duel before a field battle (docs/design/BATTLE_PARLEY.md §5.2, §6), acted out on
## the ground between the two lines. A rider of each side rides out from the front of his line; the
## two halt flank to flank in the middle (the salute) and ride on to the ends of the lists. Each pass
## the kernel recorded is a wheel about, a gallop in, a strike and its reply met at the blade's
## contact (Map3DDuel.timing) where the two halt flank to flank (Map3DDuel.pair_axis), and a gallop
## out; the last blow is the winner's and lands, and the loser's fate follows: killed (he falls and
## fades), unhorsed (thrown from the saddle, he lies beside his standing horse: Map3DRiderFall),
## captured (both ride to the winner's line) or wounded (both ride to the loser's). The winner, and
## a wounded loser, ride back to their fronts; every rider is freed as the show ends. A horn sounds
## from the crown's line as the champions ride out, and at the fate that line cheers its man's win or
## groans at his fall (Map3DUnitSound.parley_call); the winner's line raises its weapons (CHEER).
##
## It plays the battle snapshot's copied `duel_shows` rows (BattlePresentation.map_snapshot) over the
## Units layer's live pieces and reads no battle state: the kernel decided all of it before the show
## begins, so skipping it changes nothing. Real seconds, a stopped clock too; a left click ends it
## (take_click, through Map3DInput). Its timeline is laid out once, as the duel begins, and posed from
## its seconds alone: nothing varies at random, a pass's striker is hashed from the duel's key.

const NAME := "DuelShow"
const ARM := "cavalry"  ## the champions' model (army_art.csv): the cavalry's knight, his horse the commander's
const CREST := "cavalry_crest"  ## the champion's helm crest in the model, hidden on every other figure (cavalry.tscn)
const STRIKE := "ATTACK_THRUST"

## A blow still to land.
class Landing:
	var at := 0.0  ## seconds into the duel
	var striker := 0  ## of the two champions
	var kind := ""  ## how the other takes it: BLOCK or HIT

	func _init(p_at: float, p_striker: int, p_kind: String) -> void:
		at = p_at
		striker = p_striker
		kind = p_kind


## A call of the parley still to sound.
class Call:
	var at := 0.0
	var kind := ""  ## HORN, then CHEER or GROAN

	func _init(p_at: float, p_kind: String) -> void:
		at = p_at
		kind = p_kind


## A man of the winner's line still to raise his weapon.
class Cheer:
	var at := 0.0
	var anim: AnimationPlayer
	var clip := ""
	var blend_s := 0.0


var __ctx: Map3DContext
var __cam: Map3DCameraView  ## the view the champions' scale follows and their sounds are heard from
var __duels: Map3DDuelDriver  ## the layer's front-rank duels: their bursts and blow sounds (null: none)
var __pieces: Dictionary = {}  ## the layer's live pieces, code -> Map3DPiece
var __pending: Array = []  ## the last snapshot's rows not yet shown
var __shown: Dictionary = {}  ## key -> true: every duel shown
var __t := 0.0  ## real seconds into the duel
var __end := 0.0  ## when it ends
var __riders: Array[Map3DDuelRider] = []  ## the two champions, the crown's first
var __blows: Array[Landing] = []  ## the blows still to land, in time order
var __calls: Array[Call] = []  ## the parley's calls still to sound, in time order
var __crown: Node3D  ## the crown's block, where its calls sound from
var __cheers: Array[Cheer] = []  ## the winner's line's figures still to raise their weapons, in time order


func _init() -> void:
	name = NAME


func bind(ctx: Map3DContext, cam: Map3DCameraView, duels: Map3DDuelDriver) -> void:
	__ctx = ctx
	__cam = cam
	__duels = duels


## The battle snapshot's `duel_shows` rows: a duel not yet shown plays once both its champions'
## battle blocks are drawn (`pieces`: the layer's own, read as they stand when it begins).
func apply(shows: Array, pieces: Dictionary) -> void:
	__pieces = pieces
	__pending = shows.filter(func(row: Dictionary) -> bool: return not __shown.has(String(row.get("key", ""))))
	__start()


func playing() -> bool:
	return not __riders.is_empty()


## The two champions while a duel plays, the crown's first (tests).
func riders() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for rider in __riders:
		out.append(rider.piece.build.node)
	return out


## Ends the duel now: both riders freed.
func finish() -> void:
	for rider in __riders:
		rider.piece.build.node.queue_free()
	__riders.clear()
	__blows.clear()
	__calls.clear()
	__cheers.clear()


## A left click while a duel plays ends it; whether the click was the show's.
func take_click(event: InputEvent) -> bool:
	var mb := event as InputEventMouseButton
	if not playing() or mb == null or not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return false
	finish()
	return true


func _process(delta: float) -> void:
	if not playing():
		__start()
		return
	__t += delta
	if __t >= __end:
		finish()
		return
	__pose()


## Begins the first waiting duel whose two blocks stand drawn.
func __start() -> void:
	if playing() or __ctx == null:
		return
	for row: Dictionary in __pending:
		var crown: Map3DPiece = __pieces.get(String(row.get("crown_code", "")))
		var enemy: Map3DPiece = __pieces.get(String(row.get("enemy_code", "")))
		if lined(crown) and lined(enemy):
			__shown[String(row["key"])] = true
			__pending.erase(row)
			__begin(row, crown, enemy)
			return


## Whether `piece` stands on the field as a battle block.
static func lined(piece: Map3DPiece) -> bool:
	return piece != null and piece.in_battle() and not piece.battle.groups.is_empty()


## Lays out the whole duel of `row` between the blocks `crown` and `enemy`, and poses its first frame.
func __begin(row: Dictionary, crown: Map3DPiece, enemy: Map3DPiece) -> void:
	var champions: Array[Map3DPiece] = [__new_champion(__ctx.repo), __new_champion(__ctx.repo)]
	if champions.has(null):
		return  # no model to ride (Map3DFormation warned)
	var repo := __ctx.repo
	var fronts: Array[Vector2] = [front(__ctx, crown), front(__ctx, enemy)]
	var u := (fronts[1] - fronts[0]).normalized()  # from the crown's line to the foe's
	if u == Vector2.ZERO:
		u = WarFront.facing_vector(crown.battle.facing_deg)
	var mid := (fronts[0] + fronts[1]) / 2.0
	__riders = [__rider(champions[0], crown), __rider(champions[1], enemy)]
	var spacing := Map3DDuel.pair_spacing(__riders[0].duellist, __riders[1].duellist, repo.bal("map3d_duel_close_h"),
		repo.bal("map3d_melee_press_h"), repo.bal("map3d_melee_skin_m"))
	var clear := __riders[0].length  # a horse's length off each front
	var width := __riders[0].width
	var ride := repo.bal("map3d_duel_ride_s")
	var turn := repo.bal("map3d_duel_turn_s")
	var run := maxf(repo.bal("map3d_duel_pass_s") - turn - __exchange(__riders[0], "BLOCK").end, 0.0) / 2.0
	# the lists' half length: what a natural gallop covers in a pass's run, at most the ground between the lines
	var half := clampf(__riders[0].gallop * run, 0.0, maxf(fronts[0].distance_to(fronts[1]) / 2.0 - clear - spacing / 2.0, 0.0))
	var passes := maxi(int(row.get("passes", 1)), 1)
	var won := 0 if String(row.get("winner", "")) == String(row.get("crown_side", "")) else 1  # the winner is a side
	var t := 0.0
	__t = 0.0
	__blows.clear()
	# pass 0 is the salute; the crown rides toward the foe's line on the even ones
	for p in passes + 1:
		var d := u if p % 2 == 0 else -u
		var axis := Map3DDuel.pair_axis(d, __riders[0].duellist, __riders[1].duellist) * spacing / 2.0
		var right := Vector2(-d.y, d.x)  # the crown's champion's right on this pass
		var lat := axis.dot(right)
		axis = d * axis.dot(d) + right * (1.0 if lat >= 0.0 else -1.0) * maxf(absf(lat), width)  # they ride past flank to flank, never through
		var meet: Array[Vector2] = [mid - axis, mid + axis]  # where they halt for the blow, each facing his way
		var start := 0.0 if p == 0 else t + turn
		var leg := ride / 4.0 if p == 0 else run
		var halt := ride / 2.0
		for i in 2:
			var way := d if i == 0 else -d
			__riders[i].ride_to(start, meet[i] - way * half, p > 0)  # wheeled about onto this pass's lane
			__riders[i].ride_to(start + leg, meet[i])
			if p == 0:  # the salute fills the halt
				__riders[i].act(start + leg, "SALUTE", false, __riders[i].clip_s("SALUTE") / maxf(halt, 0.0001))
		if p > 0:
			var striker := won if p == passes else (0 if Map3DMarchLag.unit("%s|%d" % [row.get("key", ""), p]) < 0.5 else 1)
			halt = __strike(start + leg, striker, "HIT" if p == passes else "BLOCK")
		if p == passes:
			t = start + leg + halt
			break
		for i in 2:
			var way := d if i == 0 else -d
			__riders[i].ride_to(start + leg + halt, meet[i])
			__riders[i].ride_to(start + leg + halt + leg, meet[i] + way * half)
		t = start + leg + halt + leg
	__fate(String(row.get("fate", "")), won, t, fronts, u, clear)
	__crown = crown.node()
	__calls = [Call.new(0.0, "HORN"), Call.new(t, "CHEER" if won == 0 else "GROAN")]  # at the fate: his man won, or fell
	__cheers = __cheering(crown if won == 0 else enemy, String(row.get("crown_code" if won == 0 else "enemy_code", "")), t)
	__end = minf(__end, repo.bal("map3d_duel_show_s"))
	__pose()


## A champion's own piece: one figure of the cavalry's knight, built as every piece is; null when
## its model is missing.
static func __new_champion(repo: DataRepository) -> Map3DPiece:
	return Map3DFormation.of_regiment(repo, Unit.from_row({"regiment_code": NAME, "figure": ARM}), 1, 1.0)


## The champion `champion` of `block`'s side, in the block's colours and his crest, not yet
## posed.
func __rider(champion: Map3DPiece, block: Map3DPiece) -> Map3DDuelRider:
	var repo := __ctx.repo
	var build := champion.build
	var node := build.node
	add_child(node)  # no owner: never saved into the authored scene
	var art: Dictionary = repo.army_art.get(ARM, {})
	var k := Map3DUnits.scale_for(repo, repo.bal("map3d_fov_deg"), __cam.view_size.y,
		Map3DGeometry.distance_for_bar(repo, __ctx.meta, repo.bal("map3d_zoom_start_scale"), __cam.view_size.y),
		build.height_m, build.size)
	if block.looks.has_tint:
		Map3DUnitDress.paint(champion, block.looks.tint, GameArt.table(GameArt.UNIT_REALM_TINT))
	Map3DFigureFront.apply(node)  # drawn over houses and woods
	Map3DUnitGround.shade(repo, champion)
	var crest := node.find_child(CREST, true, false) as Node3D
	if crest != null:
		crest.visible = true  # its dye is the tunic mask's, so the dress above paints it in his realm's colour
	var anim: AnimationPlayer = build.anims[0] if not build.anims.is_empty() else null
	var out := Map3DDuelRider.new()
	out.piece = champion
	out.anim = anim
	out.duellist = Map3DDuellist.new(NAME)
	out.duellist.child = champion
	out.duellist.anim = anim
	out.duellist.art = art
	out.duellist.h = build.height_m * k
	out.scale = k
	out.length = 2.0 * build.extent.y * k
	out.width = build.extent.x * k
	out.gallop = build.stride_m / maxf(build.clip_s, 0.0001) * k
	out.walk = repo.bal("map3d_duel_walk_stride_m") / maxf(out.clip_s("MARCH_WALK"), 0.0001) * k
	out.look = Map3DCourierRide.Fading.new(node, anim)
	if anim != null:
		out.skeleton = Map3DLocomotionPolicy.skeleton(anim)
	if out.skeleton != null:
		out.bones = Map3DRiderFall.rider(repo, out.skeleton)
	return out


## A battle block's first-rank front, at its middle, world XZ: where its figures stand.
static func front(ctx: Map3DContext, piece: Map3DPiece) -> Vector2:
	var points := PackedVector2Array()
	var reaches := PackedFloat32Array()
	for group: Map3DPiece.Group in piece.battle.groups:
		var figure := group.figure.build
		points.append(Map3DBattleGroups.stand_xz(ctx, piece, group))
		reaches.append(figure.extent.y * figure.node.global_basis.get_scale().x)
	return Map3DCommanderRider.front_of(points, reaches, WarFront.facing_vector(piece.battle.facing_deg))


## The strike of rider `striker` and the other's `reply`, the two halted from `at`: when each
## clip starts and the blow lands; how long the two stand at it.
func __strike(at: float, striker: int, reply: String) -> float:
	var timing := __exchange(__riders[striker], reply)
	__riders[striker].act(at + timing.strike_at, STRIKE)
	__riders[1 - striker].act(at + timing.reply_at, reply)
	__blows.append(Landing.new(at + timing.contact_at, striker, reply))
	return timing.end


## `rider`'s STRIKE met by `reply` (both riders are one arm).
func __exchange(rider: Map3DDuelRider, reply: String) -> Map3DDuel.Timing:
	var contact := Map3DDuel.contact_of(rider.duellist.art)
	return Map3DDuel.timing(rider.clip_s(STRIKE), float(contact.get(STRIKE, 0.0)),
		rider.clip_s(reply), float(contact.get(reply, 0.0)))


## The loser's fate from `t`, after the last blow, then the survivors' ride back to their fronts,
## each on his own lane (as he stood for the blow), so the two ride past flank to flank.
func __fate(fate: String, won: int, t: float, fronts: Array[Vector2], u: Vector2, clear: float) -> void:
	var repo := __ctx.repo
	var lost := 1 - won
	var turn := repo.bal("map3d_duel_turn_s")
	var after := t + repo.bal("map3d_duel_fate_s")
	var across := Vector2(-u.y, u.x)
	var lane := func(i: int) -> Vector2: return across * (__riders[i].last_xz() - (fronts[0] + fronts[1]) / 2.0).dot(across)
	var home: Array[Vector2] = [fronts[0] + u * clear + lane.call(0), fronts[1] - u * clear + lane.call(1)]
	var inward: Array[Vector2] = [u, -u]  # from each line toward the middle
	var back: Array = [won, lost]  # who rides home after it
	match fate:
		"killed":
			__riders[lost].act(t, "DEATH", true)
			__riders[lost].still_at = t
			__riders[lost].fades_at = t + __riders[lost].clip_s("DEATH")
			back = [won]
		"unhorsed":  # he lies where he fell until the show ends
			__riders[lost].thrown_at = t
			__riders[lost].still_at = t
			back = [won]
		"captured", "wounded":  # the prisoner led to the winner's line; the wounded man seen back to his own
			var line := won if fate == "captured" else lost
			var to: Array[Vector2] = [home[line] - lane.call(line), home[line] - lane.call(line) + inward[line] * clear]
			if fate == "captured":  # led at a walk: as long as the farther of the two takes at his walk's pace,
				# but no longer than the show leaves before its stand at the line (wider ground walks faster:
				# the walk's clip plays at the ground covered, so the hooves still keep it)
				for i in 2:
					var who := lost if i == 0 else won
					var walk_s := __riders[who].last_xz().distance_to(to[i] + lane.call(who)) / maxf(__riders[who].walk, 0.0001)
					after = maxf(after, t + turn + walk_s)
				after = minf(after, maxf(repo.bal("map3d_duel_show_s") - repo.bal("map3d_duel_return_s"), t + repo.bal("map3d_duel_fate_s")))
			for i in 2:
				var who := lost if i == 0 else won
				__riders[who].ride_to(t + turn, __riders[who].last_xz())
				__riders[who].ride_to(after, to[i] + lane.call(who))
				if fate == "captured":  # led away at a walk, his captor beside him
					__riders[who].walks_at = t + turn
			back = [] if fate == "captured" else [won]
	var end := after + repo.bal("map3d_duel_return_s")
	for i: int in back:
		__riders[i].ride_to(after + (turn if fate == "wounded" else 0.0), __riders[i].last_xz())
		__riders[i].ride_to(end, home[i])
	__end = end


## Every rider stood, turned, planted and played at the show's second; the blows due land.
func __pose() -> void:
	var repo := __ctx.repo
	for rider in __riders:
		var place := rider.place(__t)
		var xz := place.xz
		var facing := rider.yaw(minf(__t, rider.still_at), repo.bal("map3d_duel_turn_s"))
		rider.piece.build.node.transform = Transform3D(Basis(Vector3.UP, facing).scaled(Vector3.ONE * rider.scale),
			Vector3(xz.x, __ctx.height_at(xz), xz.y))
		Map3DUnitRig.plant(repo, __ctx.height_at, rider.piece)
		if __t >= rider.thrown_at:
			Map3DRiderFall.pose(rider.anim, rider.skeleton, rider.bones, "STANDBY", __t - rider.thrown_at, __t - rider.thrown_at)
		else:
			__play(rider, place.velocity.length())
		if __t >= rider.fades_at:
			Map3DCourierRide.apply(rider.look, Map3DFall.alpha(__t - rider.fades_at, repo.bal("map3d_fall_hold_s"), repo.bal("map3d_fall_fade_s")))
	while not __blows.is_empty() and __blows[0].at <= __t:
		var blow: Landing = __blows.pop_front()
		__land(__riders[blow.striker].duellist, __riders[1 - blow.striker].duellist, blow.kind)
	while not __calls.is_empty() and __calls[0].at <= __t:
		var parley: Call = __calls.pop_front()
		if is_instance_valid(__crown):
			Map3DUnitSound.parley_call(repo, __cam.camera, __crown, parley.kind)
	while not __cheers.is_empty() and __cheers[0].at <= __t:
		__cheer(__cheers.pop_front())


## The winner's line raises its weapons at the fate `t` (BATTLE_PARLEY.md §6): each figure of `piece`
## (block `code`) whose arm has a CHEER (army_art.csv `duel`) from its own hashed share of
## map3d_duel_cheer_spread_s after `t`, so the line never moves as one; in time order.
func __cheering(piece: Map3DPiece, code: String, t: float) -> Array[Cheer]:
	var clips: Array = Map3DClipChain.of_column(__ctx.repo.army_art.get(piece.build.model, {}), "duel").get("CHEER", [])
	var out: Array[Cheer] = []
	if clips.is_empty():
		return out
	var anims := piece.build.anims
	for i in anims.size():
		var cheer := Cheer.new()
		cheer.at = t + Map3DMarchLag.unit("%s|CHEER|%d" % [code, i]) * __ctx.repo.bal("map3d_duel_cheer_spread_s")
		cheer.anim = anims[i]
		cheer.clip = clips[Map3DClipChain.pick(code + "|CHEER", i, 0, clips.size())]
		cheer.blend_s = piece.clip.blend_s
		out.append(cheer)
	out.sort_custom(func(a: Cheer, b: Cheer) -> bool: return a.at < b.at)
	return out


## A figure of the winner's line plays its CHEER once, over its piece's blend, then the clip it was playing (its block's action).
func __cheer(cheer: Cheer) -> void:
	var anim := cheer.anim
	if not is_instance_valid(anim) or anim.has_meta("duel"):
		return  # a front-rank duellist's pair plays it (Map3DDuelDriver)
	var clip := Map3DAnimator.clip_named(anim, cheer.clip)
	if clip == "":
		return
	var back := anim.current_animation
	Map3DAnimator.play(anim, clip, cheer.blend_s)
	if back != "" and back != clip:
		Map3DAnimator.queue(anim, back)


## `rider`'s clip now: his last act while it lasts, else his gait paced to his `speed` on the
## ground, else STANDBY.
func __play(rider: Map3DDuelRider, speed: float) -> void:
	if rider.anim == null:
		return
	var repo := __ctx.repo
	var act := rider.act_at(__t)
	var walks := __t >= rider.walks_at
	var situation := Map3DSituations.COMMANDER_STANDING
	var rate := 1.0
	if act != null:
		situation = Map3DSituations.COMMANDER_FIGHTING  # he fights as his block's commander does
		rate = act.rate
	elif speed > 0.001:
		situation = Map3DSituations.COMMANDER_WALK if walks else Map3DSituations.COMMANDER_GALLOP
		rate = clampf(speed / maxf(rider.walk if walks else rider.gallop, 0.0001), repo.bal("map3d_unit_anim_min"), repo.bal("map3d_unit_anim_max"))
	var row := Map3DAnimator.row_of(repo.map3d_animation, situation)
	var action := act.clip if act != null else String(row["action"])
	var began := act.at if act != null else -1.0
	var named := Map3DAnimator.clip_named(rider.anim, action)
	if named != "" and (rider.playing != action or rider.playing_at != began):
		rider.playing = action
		rider.playing_at = began
		if act != null:
			Map3DAnimator.play_at(rider.anim, named, float(row["blend_s"]), (__t - began) * rate)
		else:
			Map3DAnimator.play(rider.anim, named, float(row["blend_s"]))
	rider.anim.speed_scale = rate


## A blow of `s` on `d` lands (`kind` HIT or BLOCK): the layer's impact burst and its clash or thud.
func __land(s: Map3DDuellist, d: Map3DDuellist, kind: String) -> void:
	var turn := Map3DDuelBout.Turn.new()
	turn.striker = s
	turn.target = d
	turn.kind = kind
	var impacts: Array[Map3DDuelBout.Blow] = []
	Map3DDuelMelee.contact(turn, Map3DDuelTune.of(__ctx.repo), impacts, __duels.bursts if __duels != null else null)
	if __duels != null:
		__duels.sound.play_impacts(__ctx.repo, __cam.camera, impacts)
