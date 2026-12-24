extends SceneTree
## Plays a build for a moment and says whether it holds what the game needs: a file an export left
## out is an error, a warning, or a map that is silently bare. Run inside a pack, away from the
## project, with the editor's Godot (a release build takes no script):
##
##   Godot --headless --path . --export-pack Linux /tmp/check/game.pck
##   mkdir -p /tmp/check/addons/terrain_3d/bin && cp addons/terrain_3d/bin/libterrain.linux.* /tmp/check/addons/terrain_3d/bin/
##   cd /tmp/check && Godot --headless --main-pack game.pck -s <project>/tools/export_check.gd [-- --days 5]
##
## A pack holds no native library (a whole export lays them beside it), hence the copy; without it
## the map cannot open. It opens the title, takes the throne, reads both languages, lets days pass and opens the 3D map
## and the war room. Every error the game prints and every missing piece is a FAULT; exits 1 on one.

## What a headless run prints whatever the build holds.
const NOT_THE_BUILDS := ["superuser", "leaked", "still in use at exit", "is deprecated"]


class Ear:
	extends Logger
	var heard: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool,
			_error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		var what := rationale if rationale != "" else code
		if not NOT_THE_BUILDS.any(func(known: String) -> bool: return known in what):
			heard.append("%s (%s, %s:%d)" % [what, function, file, line])


var __ear := Ear.new()
var __faults: Array[String] = []


func _initialize() -> void:
	OS.add_logger(__ear)
	__check.call_deferred()


func __check() -> void:
	var args := OS.get_cmdline_user_args()
	var days := int(args[args.find("--days") + 1]) if "--days" in args else 5
	var game: GameRoot = load("res://scenes/game_root.tscn").instantiate()
	root.add_child(game)
	await __until(func() -> bool: return game.session == null or game.overlays_are_ready())
	if game.session == null:
		__end(["the tables did not load"])
		return
	__say(not FileAccess.file_exists("res://.env"), "no .env in the build")
	game.begin_new_reign()
	await __until(func() -> bool: return game.reign_screen() != null)
	var session := game.session
	__say(session.kernel.state != null, "a reign begins")
	if session.kernel.state == null:
		__end([])
		return
	var event: String = session.kernel.data.event_titles.keys()[0]
	var said: Array[String] = []
	for lang: String in ["en", "zh"]:
		game.game_settings.set_language(lang)
		await process_frame
		said.append(TranslationServer.translate("intel.wealth.rich") + "|" + Words.story_scene(session.kernel.data, event))
	__say(said[0] != said[1] and not "intel.wealth" in said[0] + said[1], "words in English and Chinese")
	game.game_settings.set_language("en")
	__say(not OpeningNarration.beats(session.kernel.data).is_empty(), "the opening's story")
	var from: int = session.kernel.state.absolute_day()
	for i in days:
		session.run(&"advance_day")
		await process_frame
	__say(session.kernel.state.absolute_day() > from, "days pass (%d)" % (session.kernel.state.absolute_day() - from))
	await __until(func() -> bool: return game.reign_screen().map3d_view() != null and game.reign_screen().map3d_view().is_loaded())
	var map := game.reign_screen().map3d_view()
	__say(map != null and map.is_loaded(), "the 3D map opens")
	game.tools.toggle_war_room()
	await __until(func() -> bool: return game.war_room_screen().visible)
	for i in 60:
		await process_frame
	__say(game.war_room_screen().visible, "the war room opens")
	game.queue_free()
	await process_frame
	__end([])


func __say(holds: bool, what: String) -> void:
	print("%s  %s" % ["ok   " if holds else "FAULT", what])
	if not holds:
		__faults.append(what)


func __until(done: Callable, frames := 3000) -> void:
	for i in frames:
		if done.call():
			return
		await process_frame


func __end(more: Array) -> void:
	for what: String in more + __ear.heard:
		print("FAULT  ", what)
	quit(1 if not (more + __faults + __ear.heard).is_empty() else 0)
