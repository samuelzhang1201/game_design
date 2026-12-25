class_name Map3DUnitSound
extends RefCounted
## The MARCH's sound: a piece
## walking its MARCH clip plays its arm's loop (GameArt.UNIT_SOUNDS, keyed by
## army_art.csv `piece`) from an AudioStreamPlayer3D on its node, so it pans
## with where it stands on screen. An arm on foot has a loop per GROUND
## (Map3DDustGround.TREADS) and plays the one its column treads on.
## The loudness is the CAMERA's distance, not the kernel's attenuation (a miniature's world spans 400 m to 150 km of zoom):
## full at `map3d_unit_sound_near_m`, down to `_floor_db` at `_far_m`, silent
## past it, and only the `_voices` nearest marching pieces sound at once.
## View-only: nothing here reaches the kernel, no RNG (each loop's start is hashed).

const SILENT_DB := -80.0


## A one-shot of the arrow rain, sounded at a point of the world.
class PointSound:
	var kind := ""  ## SHOT a bow, ARROW a landing (GameArt.VOLLEY_SOUNDS)
	var at := Vector3.ZERO

	func _init(p_kind: String, p_at: Vector3) -> void:
		kind = p_kind
		at = p_at


## code -> AudioStreamPlayer3D, a child of that piece's node (freed with it).
var _players: Dictionary = {}
var _leaving: Array = []  ## loops of a ground left behind, easing out under the new one
var _trodden: Dictionary = {}  ## code -> {tread: how much of it lately, "now": the one it sounds}
var ground: Map3DDustGround  ## names what a column treads on; null (no map): grass
var _hits: Array = []  ## the duel blows' live one-shots (play_impacts)
var _points: Array = []  ## the arrow rain's live one-shots (play_points)
var _swings: Array = []  ## the strikes' live whooshes (play_swings)
var swings: Array[Map3DDuelBout.Blow] = []  ## the strikes told and not yet sounded (Map3DDuelMelee.swing), drained by play_swings


## The loudness, dB, of a march heard from `dist_m`; SILENT_DB past far.
static func gain_db(repo: DataRepository, dist_m: float) -> float:
	var near := repo.bal("map3d_unit_sound_near_m")
	var far := repo.bal("map3d_unit_sound_far_m")
	if dist_m > far:
		return SILENT_DB
	var t := clampf((dist_m - near) / maxf(far - near, 0.001), 0.0, 1.0)
	return lerpf(repo.bal("map3d_unit_sound_db"), repo.bal("map3d_unit_sound_floor_db"), t)


## The codes that sound: the `voices` nearest of `dists` ({code: metres}) within
## `far`, nearest first, ties by code (a fixed order).
static func voiced(dists: Dictionary, voices: int, far: float) -> Array:
	var near: Array = dists.keys().filter(func(c: String) -> bool: return float(dists[c]) <= far)
	near.sort_custom(func(a: String, b: String) -> bool:
		return a < b if float(dists[a]) == float(dists[b]) else float(dists[a]) < float(dists[b]))
	return near.slice(0, maxi(voices, 0))


## Whether a march is still heard, or easing out: sync has something to do though nobody marches.
func heard() -> bool: return not (_players.is_empty() and _leaving.is_empty())


## Each frame: the marching pieces' loops started, eased to their loudness, and the rest eased out and stopped.
func sync(repo: DataRepository, camera: Camera3D, pieces: Dictionary, delta: float) -> void:
	var dists: Dictionary = {}
	if camera != null:
		for code: String in pieces:
			var piece: Map3DPiece = pieces[code]
			var node := piece.build.node
			if piece.clip.action == Map3DLayerUnits.MARCH and node.visible \
					and node.is_inside_tree() and sound_of(piece) != null:
				dists[code] = camera.global_position.distance_to(node.global_position)
	var loud := voiced(dists, int(repo.bal("map3d_unit_sound_voices")), repo.bal("map3d_unit_sound_far_m"))
	var step_db := repo.bal("map3d_unit_sound_fade_db_s") * delta
	for code: String in loud:
		var node := (pieces[code] as Map3DPiece).build.node
		var here := ground.tread_at(Vector2(node.global_position.x, node.global_position.z)) if ground != null else Map3DDustGround.GRASS
		var player := _player_for(code, pieces[code], _tread_of(repo, code, here, delta))
		player.volume_db = move_toward(player.volume_db, gain_db(repo, float(dists[code])), step_db)
	for code: String in _players.keys():
		if loud.has(code):
			continue
		if not is_instance_valid(_players[code]):  # freed with its piece's node
			_players.erase(code)
			continue
		var player: AudioStreamPlayer3D = _players[code]
		player.volume_db = move_toward(player.volume_db, SILENT_DB, step_db)
		if player.volume_db <= repo.bal("map3d_unit_sound_floor_db") - 20.0 or not pieces.has(code):
			player.queue_free()
			_players.erase(code)
			_trodden.erase(code)
	_leaving = _leaving.filter(func(p: Variant) -> bool: return is_instance_valid(p))
	for player: AudioStreamPlayer3D in _leaving:
		player.volume_db = move_toward(player.volume_db, SILENT_DB, step_db)
		if player.volume_db <= repo.bal("map3d_unit_sound_floor_db") - 20.0:
			player.queue_free()


## The ground `code` sounds: the one it trod most over about the last
## map3d_unit_tread_s seconds. A column crosses dozens of patches a second, so the
## patch under it this frame would flicker; another must lead by a half to take over.
func _tread_of(repo: DataRepository, code: String, here: String, delta: float) -> String:
	if not _trodden.has(code):
		_trodden[code] = {"now": here}
	var held: Dictionary = _trodden[code]
	var keep := exp(-delta / maxf(repo.bal("map3d_unit_tread_s"), 0.001))
	for tread: String in Map3DDustGround.TREADS:
		held[tread] = float(held.get(tread, 0.0)) * keep + (1.0 - keep if tread == here else 0.0)
	for tread: String in Map3DDustGround.TREADS:
		if float(held[tread]) > float(held[held["now"]]) * 1.5:
			held["now"] = tread
	return held["now"]


## Every loop stopped at once (the view hidden, the pieces put away).
func silence() -> void:
	for player: Variant in _players.values() + _leaving:
		if is_instance_valid(player):
			(player as AudioStreamPlayer3D).queue_free()
	_players.clear()
	_leaving.clear()
	_trodden.clear()


## How many loops are sounding (tests).
func playing_count() -> int:
	return _players.values().filter(func(p: Variant) -> bool:
		return is_instance_valid(p) and (p as AudioStreamPlayer3D).playing).size()


## The loop `piece`'s arm marches to on `tread` (Map3DDustGround.TREADS), or null
## (an arm with none is silent). The table's entry is a loop, the same on every
## ground, or a table of loops by ground.
static func sound_of(piece: Map3DPiece, tread := Map3DDustGround.GRASS) -> AudioStream:
	var table := GameArt.table(GameArt.UNIT_SOUNDS)
	var art: Resource = table.of(piece.build.model) if table != null else null
	return (art.of(tread) if art is ArtTable else art) as AudioStream


## The sound `piece`'s arm settles into its guard with (Map3DUnitSettle), or null.
static func settle_sound_of(piece: Map3DPiece) -> AudioStream:
	var table := GameArt.table(GameArt.UNIT_SETTLE_SOUNDS)
	return table.of(piece.build.model) as AudioStream if table != null else null


## Plays `stream` once from `piece`'s node at the camera distance's loudness
## (gain_db + map3d_unit_settle_db); nothing for a hidden piece, past far, or no
## stream. The player frees itself when the sound ends.
static func one_shot(repo: DataRepository, camera: Camera3D, piece: Map3DPiece, stream: AudioStream) -> void:
	var node := piece.build.node
	_play(repo, camera, node, stream, repo.bal("map3d_unit_settle_db"), "SettleSound")


## A duel blow's one-shot (a clash on a block, a thud on a hit) on the struck
## figure's `at_node`, at gain_db + map3d_impact_db; null (refused) once `live`
## reach map3d_impact_voices, past far, or hidden. Each clip's attack is at its
## first sample, so the frame that tells the contact (its instant: there is no
## look-ahead) is the frame it sounds.
static func impact(repo: DataRepository, camera: Camera3D, at_node: Node3D, stream: AudioStream, live: int) -> AudioStreamPlayer3D:
	if live >= int(repo.bal("map3d_impact_voices")):
		return null
	return _play(repo, camera, at_node, stream, repo.bal("map3d_impact_db"), "ImpactSound")


## Each frame: the duels' contacts (Map3DDuelDriver.take_impacts) sounded, each
## while fewer than map3d_impact_voices are still ringing (the cap stops a din).
func play_impacts(repo: DataRepository, camera: Camera3D, contacts: Array[Map3DDuelBout.Blow]) -> void:
	_hits = _ring(repo, camera, contacts, _hits, "map3d_impact", "ImpactSound")


## Each frame: the strikes about to land (`swings`, drained) whoosh from their
## striker, under their own cap and level (map3d_swing_voices / _db).
func play_swings(repo: DataRepository, camera: Camera3D) -> void:
	_swings = _ring(repo, camera, swings, _swings, "map3d_swing", "SwingSound")
	swings.clear()


## `blows` sounded by kind, a SWING on its striker's node and one that met on the struck one's, while fewer than
## `<key>_voices` of `live` still ring, at gain_db + `<key>_db`; the live list.
static func _ring(repo: DataRepository, camera: Camera3D, blows: Array[Map3DDuelBout.Blow], live: Array, key: String,
		label: String) -> Array:
	live = live.filter(func(p: Variant) -> bool: return is_instance_valid(p))
	for blow in blows:
		var node: Variant = (blow.striker if blow.kind == "SWING" else blow.struck).child.build.node
		if is_instance_valid(node) and live.size() < int(repo.bal(key + "_voices")):
			var player := _play(repo, camera, node, impact_sound_of(blow.kind), repo.bal(key + "_db"), label)
			if player != null:
				live.append(player)
	return live


## The one-shot a blow of `kind` (HIT | BLOCK; SWING the strike's whoosh) sounds, or null (GameArt.UNIT_IMPACT_SOUNDS:
## each an AudioStreamRandomizer over its variants).
static func impact_sound_of(kind: String) -> AudioStream:
	var table := GameArt.table(GameArt.UNIT_IMPACT_SOUNDS)
	return table.of(kind) as AudioStream if table != null else null


## Each frame: the arrow rain's bow shots and landings (Map3DVolleys.sounds)
## sounded at their world points under `parent`, from GameArt.VOLLEY_SOUNDS at gain_db + map3d_volley_<kind>_db, while fewer than
## map3d_volley_sound_voices still ring (a whole volley is a patter, not a wall).
func play_points(repo: DataRepository, camera: Camera3D, parent: Node3D, events: Array[PointSound]) -> void:
	_points = _points.filter(func(p: Variant) -> bool: return is_instance_valid(p))
	var table := GameArt.table(GameArt.VOLLEY_SOUNDS)
	for e in events:
		if table == null or _points.size() >= int(repo.bal("map3d_volley_sound_voices")):
			return
		var player := _play(repo, camera, parent, table.of(e.kind) as AudioStream,
			repo.bal("map3d_volley_%s_db" % e.kind.to_lower()), "VolleySound", e.at)
		if player != null:
			_points.append(player)


## A parley's call of `kind` (GameArt.PARLEY_SOUNDS: HORN, CHEER or GROAN) from `node`, at gain_db +
## map3d_parley_<kind>_db; null past far, hidden, or with no sound.
static func parley_call(repo: DataRepository, camera: Camera3D, node: Node3D, kind: String) -> AudioStreamPlayer3D:
	var stream := GameArt.table(GameArt.PARLEY_SOUNDS).of(kind) as AudioStream
	return _play(repo, camera, node, stream, repo.bal("map3d_parley_%s_db" % kind.to_lower()), "ParleySound")


## `at` (a world point) places the sound there under `node`; null: at `node` itself.
static func _play(repo: DataRepository, camera: Camera3D, node: Node3D, stream: AudioStream, extra_db: float,
		label: String, at: Variant = null) -> AudioStreamPlayer3D:
	if stream == null or camera == null or node == null or not node.is_inside_tree() or not node.is_visible_in_tree():
		return null
	var db := gain_db(repo, camera.global_position.distance_to(node.global_position if at == null else at))
	if db <= SILENT_DB:
		return null
	var player := __player(label, stream)
	player.volume_db = db + extra_db
	player.finished.connect(player.queue_free)
	node.add_child(player)  # no owner: never saved
	if at != null:
		player.global_position = at
	player.get_viewport().audio_listener_enable_3d = true
	player.play()
	return player


## A player of `stream`, not yet in the tree. Every effect of the map is made here: on the effects' bus,
## whose loudness the flow sets (EffectsLoudness).
static func __player(label: String, stream: AudioStream) -> AudioStreamPlayer3D:
	var player := AudioStreamPlayer3D.new()
	player.name = label
	player.stream = stream
	player.bus = EffectsLoudness.BUS
	player.attenuation_model = AudioStreamPlayer3D.ATTENUATION_DISABLED  # the loudness is gain_db's
	return player


func _player_for(code: String, piece: Map3DPiece, tread: String) -> AudioStreamPlayer3D:
	var stream := sound_of(piece, tread)
	var start_db := SILENT_DB
	# a piece's node rebuilt under the same code frees the old player with it: check
	# the dictionary's value before a typed variable takes it (a freed one errors)
	if is_instance_valid(_players.get(code)):
		var held: AudioStreamPlayer3D = _players[code]
		if held.stream == stream:
			if not held.playing:  # stopped while the view was put away (its subtree disabled)
				held.play(_start_of(code, held.stream))
			return held
		# other ground: the old loop eases out while the new one rises from 20 dB
		# under it, so the two cross instead of leaving a hole
		_leaving.append(held)
		held.name = "MarchSoundLeft"
		start_db = maxf(held.volume_db - 20.0, SILENT_DB)
	var player := __player("MarchSound", stream)
	player.volume_db = start_db
	piece.build.node.add_child(player)  # no owner: never saved
	player.get_viewport().audio_listener_enable_3d = true  # the map's SubViewport: its camera hears
	player.play(_start_of(code, player.stream))
	_players[code] = player
	return player


## Where `code`'s loop starts, seconds: its own hashed point, so pieces sound out of step.
static func _start_of(code: String, stream: AudioStream) -> float:
	var length := stream.get_length() if stream != null else 0.0
	return fmod(float(absi(hash(code)) % 10000) / 10000.0 * length, maxf(length, 0.001))
