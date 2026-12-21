extends SceneTree
## Look check of the INSTALLED commander (scenes/models/units/commander.tscn) in a real Godot
## window, under the map's own environment and sun: one shot per clip with four figures abreast
## at four phases of it, each under another realm's flag (Map3DCommanderFigure.set_flag), the
## installed cavalry beside the STANDBY row for scale and metal, and side-on shots of two
## standing figures: the cloth's two faces in the sun, then seen from behind the sun. Never --headless (no 3D is rendered there):
##
##   Godot --path . --resolution 2560x1440 -s tools/units3d/commander_arp/review.gd -- --out DIR [--backlight F]
##
## --phase-shift F adds F to the four phases (0.125 gives the other four of eight).
## Writes DIR/<CLIP>.png, banner_front.png, banner_back.png, banner_shade.png. --backlight brackets the cloth's
## backlight (light through the sheet, 0 off .. 1) for the shots only; the kept value is the scene's.
##
##   … review.gd -- --out DIR --tint [--mask PNG] [--lum F] [--trapper PNG,F] [--cavalry-lum F]
##
## shoots the REALM TINT instead (Map3DCommanderFigure.set_tint): the commander in four realms' colours, each
## beside a foot soldier and a horseman of that realm dressed by Map3DUnitDress (the dye must read as the
## same), from his right, his left and behind (DIR/tint_right.png, tint_left.png, tint_behind.png), and two
## of them close from both quarters (tint_close_front.png, tint_close_back.png) for bleed and slivers.
## --mask draws another tunic mask and --lum another `tunic_luminance` for the shots only (a bracket's candidates);
## --trapper draws another mask and `tunic_luminance` on the trapper's pass (the overlay's next pass), and
## --cavalry-lum another `tunic_luminance` on the cavalry's own overlay (the two are kept equal: one horse).
## The horsemen of the same two realms are shot close too (tint_close_cavalry_front.png, …_back.png).

const CLIPS: Array[String] = ["MARCH", "MARCH_WALK", "STANDBY", "COMMAND"]
const PHASES: Array[float] = [0.0, 0.25, 0.5, 0.75]
const GAP := 3.6  ## metres between the figures of a row
const TURN := 125.0  ## degrees: three-quarter on, as the map stands a mounted piece (army_art.csv stand_deg)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[args.find("--out") + 1]
	DirAccess.make_dir_recursive_absolute(out)
	var world := Node3D.new()
	root.add_child(world)
	var cam := _stage(world)
	if args.has("--tint"):
		var overlay := GameArt.table(GameArt.UNIT_REALM_TINT).of(Map3DCommanderFigure.TINT) as ShaderMaterial
		if args.has("--lum"):
			overlay.set_shader_parameter("tunic_luminance", float(args[args.find("--lum") + 1]))
		if args.has("--cavalry-lum"):
			(GameArt.table(GameArt.UNIT_REALM_TINT).of("cavalry") as ShaderMaterial).set_shader_parameter(
				"tunic_luminance", float(args[args.find("--cavalry-lum") + 1]))
		if args.has("--trapper"):
			var pair: PackedStringArray = args[args.find("--trapper") + 1].split(",")
			var horse := overlay.next_pass as ShaderMaterial
			horse.set_shader_parameter("tunic_mask", _texture(pair[0]))
			horse.set_shader_parameter("tunic_luminance", float(pair[1]))
		await _tint(world, cam, out, args[args.find("--mask") + 1] if args.has("--mask") else "")
		quit()
		return
	var flags: Array = (load("res://assets/2D/flags/realms/national_flags.tres") as ArtTable).art.values()
	var scene := load(Map3DCommanderFigure.SCENE) as PackedScene
	var row := Node3D.new()
	world.add_child(row)
	var figs: Array[Node3D] = []
	for i in PHASES.size():
		var fig := scene.instantiate() as Node3D
		fig.position.x = (i - 1.5) * GAP
		fig.rotation.y = deg_to_rad(TURN)  # the installed figure faces -Z
		row.add_child(fig)
		figs.append(fig)
	var knight := (load("res://scenes/models/units/cavalry.tscn") as PackedScene).instantiate() as Node3D
	knight.position.x = 2.5 * GAP
	knight.rotation.y = deg_to_rad(TURN)
	knight.visible = false
	row.add_child(knight)
	await process_frame  # an AnimationPlayer resolves its root only once in the tree
	if args.has("--backlight"):
		var mesh: MeshInstance3D = Map3DUnits.meshes(figs[0])[0]
		var cloth := mesh.get_surface_override_material(Map3DCommanderFigure.cloth_surface(mesh)) as BaseMaterial3D
		var light := float(args[args.find("--backlight") + 1])
		cloth.backlight_enabled = light > 0.0
		cloth.backlight = Color(light, light, light)
	for c in CLIPS.size():
		for i in figs.size():
			Map3DCommanderFigure.set_flag(figs[i], flags[(c + i) % flags.size()] as Texture2D)
			_pose(figs[i], CLIPS[c], PHASES[i] + (float(args[args.find("--phase-shift") + 1]) if args.has("--phase-shift") else 0.0))
		knight.visible = CLIPS[c] == "STANDBY"
		if knight.visible:
			_pose(knight, "STANDBY", 0.0)
		cam.fov = 30.0
		cam.position = Vector3(6.5 if knight.visible else 4.0, 4.2, 21.0 if knight.visible else 17.5)
		cam.look_at(Vector3(1.8 if knight.visible else 0.0, 2.1, 0.0))
		await _shoot("%s/%s.png" % [out, CLIPS[c]])
	knight.visible = false
	for i in figs.size():
		figs[i].visible = i == 1 or i == 2  # a pale flag and a dark one with a charge that has a left and a right
	for shot: Array in [["front", 1.0, 1.0], ["back", -1.0, 1.0], ["shade", 1.0, -1.0]]:
		for i in [1, 2]:
			figs[i].rotation.y = deg_to_rad(90.0 * float(shot[1]))  # side on: the cloth's one face, then its other
			_pose(figs[i], "STANDBY", 0.0)
		cam.fov = 24.0
		cam.position = Vector3(0.0, 3.2, 16.0 * float(shot[2]))  # "shade": from behind the sun, the unlit faces
		cam.look_at(Vector3(0.0, 2.6, 0.0))
		await _shoot("%s/banner_%s.png" % [out, shot[0]])
	quit()


## Four realms abreast: commander, foot soldier, horseman, each in his realm's dye.
func _tint(world: Node3D, cam: Camera3D, out: String, mask: String) -> void:
	var repo := DataRepository.load_all("res://data")
	var flags := load("res://assets/2D/flags/realms/national_flags.tres") as ArtTable
	var tints := GameArt.table(GameArt.UNIT_REALM_TINT)
	var models := GameArt.table(GameArt.ARMY_MODELS)
	if mask != "":
		(tints.of(Map3DCommanderFigure.TINT) as ShaderMaterial).set_shader_parameter("tunic_mask", _texture(mask))
	var groups: Array[Node3D] = []
	var slots: Array[String] = ["player_realm", "raider_realm", "neighbor_realm", "empire_realm"]
	for g in slots.size():
		var realm := repo.resolve_realm(slots[g])
		var group := Node3D.new()
		group.position.x = (g - 1.5) * 7.0
		world.add_child(group)
		groups.append(group)
		var he := (load(Map3DCommanderFigure.SCENE) as PackedScene).instantiate() as Node3D
		group.add_child(he)
		Map3DCommanderFigure.set_flag(he, Map3DNationalFlag.texture_for(repo, flags, realm))
		Map3DCommanderFigure.set_tint(he, repo, realm)
		var places := {"infantry": Vector3(-1.9, 0.0, 0.3), "cavalry": Vector3(2.3, 0.0, 0.0)}
		for model: String in places:
			var fig := (models.of(model) as PackedScene).instantiate() as Node3D
			fig.position = places[model]
			group.add_child(fig)
			var b := Map3DPieceBuild.new()
			b.figs = [fig]
			b.model = model
			Map3DUnitDress.dress(repo, Map3DPiece.new(b), realm, tints)
	await process_frame
	for group in groups:
		for fig: Node3D in group.get_children():
			_pose(fig, "STANDBY", 0.0)
	for shot: Array in [["right", -90.0], ["left", 90.0], ["behind", 0.0]]:
		for group in groups:
			for fig: Node3D in group.get_children():
				fig.rotation.y = deg_to_rad(float(shot[1]))  # the installed figures face -Z
		cam.fov = 30.0
		cam.position = Vector3(0.0, 4.6, 27.0)
		cam.look_at(Vector3(0.0, 1.9, 0.0))
		await _shoot("%s/tint_%s.png" % [out, shot[0]])
	for i in groups.size():
		groups[i].visible = i == 0 or i == 1
		groups[i].position.x = (i - 0.5) * 3.4
		for fig: Node3D in groups[i].get_children():
			fig.visible = fig == groups[i].get_child(0)
	for shot: Array in [["front", 140.0], ["back", -35.0]]:
		for group in groups:
			group.get_child(0).rotation.y = deg_to_rad(float(shot[1]))
		cam.fov = 14.0
		cam.position = Vector3(0.0, 3.4, 15.0)
		cam.look_at(Vector3(0.0, 2.25, 0.0))
		await _shoot("%s/tint_close_%s.png" % [out, shot[0]])
	for group in groups:  # the same two realms' horsemen, where the commanders stood
		group.get_child(0).visible = false
		group.get_child(2).visible = true
		group.get_child(2).position = Vector3.ZERO
	for shot: Array in [["front", 140.0], ["back", -35.0]]:
		for group in groups:
			group.get_child(2).rotation.y = deg_to_rad(float(shot[1]))
		await _shoot("%s/tint_close_cavalry_%s.png" % [out, shot[0]])


func _texture(png: String) -> Texture2D:
	var img := Image.load_from_file(png)
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)


func _pose(fig: Node3D, clip: String, phase: float) -> void:
	var anim := Map3DUnits.find_anim(fig)
	anim.speed_scale = 0.0
	anim.play(clip)
	anim.seek(phase * anim.current_animation_length, true)


func _shoot(path: String) -> void:
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(path)
	print("SHOT ", path)


## Grass-dark ground, the 3D map's environment and its sun's angle, energy and colour.
func _stage(world: Node3D) -> Camera3D:
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(80.0, 80.0)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.30, 0.34, 0.20)
	mat.roughness = 1.0
	ground.material_override = mat
	world.add_child(ground)
	var env := WorldEnvironment.new()
	env.environment = load("res://scenes/map3d/world_environment.tres")
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-48.0, 35.0, 0.0)
	sun.light_energy = 1.55
	sun.light_specular = 0.5
	sun.light_color = Color(1.0, 0.96, 0.89)
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.5
	sun.directional_shadow_max_distance = 80.0
	world.add_child(sun)
	var cam := Camera3D.new()
	world.add_child(cam)
	cam.make_current()
	return cam
