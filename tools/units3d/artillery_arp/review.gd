extends SceneTree
## Look check of the INSTALLED gun crew (scenes/models/units/artillery.tscn) in a real Godot window,
## under the map's own environment and sun: one shot per clip with four pieces abreast at four
## phases of it, the installed infantry beside the STANDBY row for scale and metal, and two close
## shots of one piece (front quarter, rear quarter). Never --headless (no 3D is rendered there):
##
##   Godot --path . --resolution 2560x1440 -s tools/units3d/artillery_arp/review.gd -- --out DIR
##
## Writes DIR/<CLIP>.png, close_front.png, close_back.png, and prints each clip's length and loop mode.

const SCENE := "res://scenes/models/units/artillery.tscn"
const CLIPS: Array[String] = ["STANDBY", "GARRISON", "MARCH", "ATTACK", "ATTACK_2", "ATTACK_3", "HIT", "DEATH"]
const PHASES: Array[float] = [0.0, 0.3, 0.6, 0.9]
const GAP := 4.2  ## metres between the pieces of a row
const TURN := 125.0  ## degrees: three-quarter on (the installed piece faces -Z)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var out: String = args[args.find("--out") + 1]
	DirAccess.make_dir_recursive_absolute(out)
	var world := Node3D.new()
	root.add_child(world)
	var cam := _stage(world)
	var scene := load(SCENE) as PackedScene
	var figs: Array[Node3D] = []
	for i in PHASES.size():
		var fig := scene.instantiate() as Node3D
		fig.position.x = (i - 1.5) * GAP
		fig.rotation.y = deg_to_rad(TURN)
		world.add_child(fig)
		figs.append(fig)
	var man := (load("res://scenes/models/units/infantry.tscn") as PackedScene).instantiate() as Node3D
	man.position.x = 2.5 * GAP
	man.rotation.y = deg_to_rad(TURN)
	man.visible = false
	world.add_child(man)
	await process_frame  # an AnimationPlayer resolves its root only once in the tree
	var anim := Map3DUnits.find_anim(figs[0])
	for clip in CLIPS:
		var a := anim.get_animation(clip)
		print("CLIP %s %.4f s loop %d tracks %d" % [clip, a.length, a.loop_mode, a.get_track_count()])
		for i in figs.size():
			_pose(figs[i], clip, PHASES[i])
		man.visible = clip == "STANDBY"
		if man.visible:
			_pose(man, "STANDBY", 0.0)
		cam.fov = 30.0
		cam.position = Vector3(1.6 if man.visible else 0.0, 4.6, 19.5 if man.visible else 17.5)
		cam.look_at(Vector3(1.6 if man.visible else 0.0, 0.9, 0.0))
		await _shoot("%s/%s.png" % [out, clip])
	man.visible = false
	for i in figs.size():
		figs[i].visible = i == 1
	figs[1].position.x = 0.0
	for shot: Array in [["front", 55.0, "ATTACK", 0.16], ["back", 235.0, "MARCH", 0.25]]:
		figs[1].rotation.y = deg_to_rad(float(shot[1]))
		_pose(figs[1], String(shot[2]), float(shot[3]))
		cam.fov = 22.0
		cam.position = Vector3(0.0, 2.6, 8.5)
		cam.look_at(Vector3(0.0, 0.85, 0.0))
		await _shoot("%s/close_%s.png" % [out, shot[0]])
	quit()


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


## Grass-dark ground, the 3D map's environment and its sun's angle, energy and colour (the commander's stage).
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
