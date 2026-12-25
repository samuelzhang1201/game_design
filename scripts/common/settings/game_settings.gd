class_name GameSettings
extends RefCounted
## The player's settings, remembered in `path` across sessions. The rows of KINDS stand in
## the title and the pause menu alike (the two must match); one of them, Graphics, opens
## the page (GraphicsPage) with the rows of GRAPHICS. This class keeps
## the values, the file and the rows' words; what a setting changes in the
## running game (the music, the effects' bus, the counter, the map) is GameRoot's, on `changed`.

## A setting turned: one of KINDS or GRAPHICS.
signal changed(kind: String)
## The Graphics row pressed: its page is asked for.
signal graphics_asked

## Where the settings are remembered. The suite's pre-run hook points it into
## its own directory.
static var path := "user://settings.cfg"

const KINDS: Array[String] = ["music", "effects", PAGE, "dev", "language"]
## The rows of the Graphics page.
const GRAPHICS: Array[String] = ["quality", "frame_cap", "fps", "daylight", "fire_shadows"]
## The row that opens the page: no setting of its own.
const PAGE := "graphics"
## The sky of the 3D map (Map3DDaylight): with the month, on its own, always day, always night.
const DAYLIGHTS: Array[String] = ["month", "own", "day", "night"]
## A switch row's meta: whether it is on.
const ON_META := &"on"
## The Quit row's kind: a row of the menu, not a setting.
const QUIT := "quit"
const BUTTON_NAMES := {"music": "MusicToggle", "effects": "EffectsLoudness", PAGE: "Graphics", "quality": "GraphicsQuality", "frame_cap": "FrameCap",
	"fps": "FpsToggle", "daylight": "Daylight", "fire_shadows": "FireShadows", "dev": "DevMode", "language": "Language"}
## The language the game starts in, the translations' fallback
## (project.godot, internationalization/locale/fallback).
const DEFAULT_LANGUAGE := "en"

var __balance: Dictionary
var __music_on := true
var __effects_percent := 100
var __dev_mode := false
var __show_fps := false
var __daylight := DAYLIGHTS[0]
var __fire_shadows := true
var __language := DEFAULT_LANGUAGE
## The rows made so far, {button, kind}: each is relabelled when its setting turns.
var __rows: Array = []

## Reads the remembered settings and applies the frame cap (a missing file
## keeps the defaults).
func load_saved(balance: Dictionary) -> void:
	__balance = balance
	FrameCap.apply(FrameCap.resolve(path, balance))
	__effects_percent = EffectsLoudness.valid(-1, balance)
	var cfg := ConfigFile.new()
	if cfg.load(path) == OK:
		__music_on = bool(cfg.get_value("audio", "music", true))
		__effects_percent = EffectsLoudness.valid(int(cfg.get_value("audio", "effects_percent", -1)), balance)
		__dev_mode = bool(cfg.get_value("game", "dev_mode", false))
		__show_fps = bool(cfg.get_value("graphics", "show_fps", false))
		__daylight = String(cfg.get_value("graphics", "daylight", DAYLIGHTS[0]))
		__fire_shadows = bool(cfg.get_value("graphics", "fire_shadows", true))
		__language = String(cfg.get_value("game", "language", DEFAULT_LANGUAGE))
	if not __daylight in DAYLIGHTS:
		__daylight = DAYLIGHTS[0]
	if not __language in languages():
		__language = DEFAULT_LANGUAGE
	TranslationServer.set_locale(__language)

func music_on() -> bool:
	return __music_on

## How loud the sound effects are, per cent (EffectsLoudness).
func effects_percent() -> int:
	return __effects_percent

## DEV MODE (on/off in the menu): the map shows
## every realm's regiments.
func dev_mode() -> bool:
	return __dev_mode

## The frame counter (on/off in the menu),
## whatever DEV MODE says.
func show_fps() -> bool:
	return __show_fps

## The 3D map's graphics tier: "auto" (the GPU's
## detection) or a graphics_quality.csv tier.
func quality() -> String:
	return Map3DQuality.setting(path)

## The tier the 3D views wear now.
func quality_here() -> String:
	return Map3DQuality.resolve_here(path)

## The frame-rate cap (FrameCap).
func frame_cap() -> int:
	return FrameCap.setting(path, __balance)

## How the 3D map's sky goes, one of DAYLIGHTS.
func daylight() -> String:
	return __daylight

## Whether the fires near the camera throw shadows by night, where the tier has any (Map3DFireShadows).
func fire_shadows() -> bool:
	return __fire_shadows

## The language the player chose: a locale with a translation file loaded.
func language() -> String:
	return __language

## The locales the player may choose from: each one whose translation file is
## loaded (locale/<lang>.po, listed in project.godot), in order.
static func languages() -> Array[String]:
	var out: Array[String] = []
	for l: String in TranslationServer.get_loaded_locales():
		if not l in out:
			out.append(l)
	out.sort()
	return out

## Speaks `code` from now on: every line looked up after this reads in it,
## and the model is asked to write in it (PromptBuilder.language_line).
func set_language(code: String) -> void:
	__language = code if code in languages() else DEFAULT_LANGUAGE
	TranslationServer.set_locale(__language)
	__remember("game", "language", __language)
	__turned("language")

## The next language in languages().
func cycle_language() -> void:
	var all := languages()
	set_language(all[(all.find(__language) + 1) % all.size()] if not all.is_empty() else DEFAULT_LANGUAGE)

func set_music_on(on: bool) -> void:
	__music_on = on
	__remember("audio", "music", on)
	__turned("music")

## The next of the effects' levels.
func cycle_effects() -> void:
	__effects_percent = EffectsLoudness.next_setting(__effects_percent, __balance)
	__remember("audio", "effects_percent", __effects_percent)
	__turned("effects")

func set_dev_mode(on: bool) -> void:
	__dev_mode = on
	__remember("game", "dev_mode", on)
	__turned("dev")

func set_show_fps(on: bool) -> void:
	__show_fps = on
	__remember("graphics", "show_fps", on)
	__turned("fps")

func set_fire_shadows(on: bool) -> void:
	__fire_shadows = on
	__remember("graphics", "fire_shadows", on)
	__turned("fire_shadows")

## The next of DAYLIGHTS.
func cycle_daylight() -> void:
	__daylight = DAYLIGHTS[(DAYLIGHTS.find(__daylight) + 1) % DAYLIGHTS.size()]
	__remember("graphics", "daylight", __daylight)
	__turned("daylight")

## A tool's override for this run only, never written to settings.cfg
## (tools/screens/snapshot_screen.gd: a shot is the game as a new player sees it).
func override_unsaved(dev_mode_on: bool, show_fps_on: bool) -> void:
	__dev_mode = dev_mode_on
	__show_fps = show_fps_on

## The next graphics choice (auto, low .. ultra).
func cycle_quality() -> void:
	Map3DQuality.save_setting(path, Map3DQuality.next_setting(quality()))
	__turned("quality")

## The next frame-rate cap, applied at once.
func cycle_frame_cap() -> void:
	FrameCap.save_setting(path, FrameCap.next_setting(frame_cap(), __balance))
	FrameCap.apply(FrameCap.resolve(path, __balance))
	__turned("frame_cap")

## A row's words.
func label(kind: String) -> String:
	match kind:
		"music":
			return Words.say(null, null, "ui.settings.music_on") if __music_on else Words.say(null, null, "ui.settings.music_off")
		"effects":
			return EffectsLoudness.label(__effects_percent)
		PAGE:
			return Words.say(null, null, "ui.settings.graphics")
		"daylight":
			return Words.say(null, null, "ui.settings.daylight", {"way": Words.word("ui.settings.daylight", __daylight)})
		"fire_shadows":
			return Words.say(null, null, "ui.settings.fire_shadows_on") if __fire_shadows else Words.say(null, null, "ui.settings.fire_shadows_off")
		"quality":
			var s := quality()
			return Words.say(null, null, "ui.settings.quality", {"tier": Words.word("ui.settings.quality", s) if s != Map3DQuality.AUTO else Words.say(null, null, "ui.settings.auto")})
		"language":
			return Words.say(null, null, "ui.settings.language", {"name": Words.say(null, null, "ui.settings.language_name")})
		"frame_cap":
			return FrameCap.label(frame_cap())
		"fps":
			return Words.say(null, null, "ui.settings.fps_on") if __show_fps else Words.say(null, null, "ui.settings.fps_off")
		QUIT:
			return Words.say(null, null, "ui.menu.quit")
	return Words.say(null, null, "ui.settings.dev_on") if __dev_mode else Words.say(null, null, "ui.settings.dev_off")

## A row pressed: a switch turns, a choice moves to the next.
func press(kind: String) -> void:
	match kind:
		"music":
			set_music_on(not __music_on)
		"effects":
			cycle_effects()
		PAGE:
			graphics_asked.emit()
		"daylight":
			cycle_daylight()
		"fire_shadows":
			set_fire_shadows(not __fire_shadows)
		"quality":
			cycle_quality()
		"frame_cap":
			cycle_frame_cap()
		"fps":
			set_show_fps(not __show_fps)
		"language":
			cycle_language()
		_:
			set_dev_mode(not __dev_mode)

## A fresh set of the rows of `kinds`, for a menu (the pause menu, the title through
## MainMenu.settings) or the Graphics page; every one is relabelled whenever its setting
## turns, wherever it stands.
func buttons(kinds := KINDS) -> Array[Button]:
	var out: Array[Button] = []
	for kind: String in kinds:
		var b := menu_button(label(kind), press.bind(kind), BUTTON_NAMES[kind])
		__mark(b, kind)
		b.name = BUTTON_NAMES[kind]
		b.text = label(kind)   # as it reads once relabelled, FPS in capitals
		__rows.append({"button": b, "kind": kind})
		out.append(b)
	return out

## The menu's Quit row, beside the settings rows and relabelled with them
## (`reword`); `handler` is what quitting does where the menu stands.
func quit_button(handler: Callable) -> Button:
	var b := menu_button(label(QUIT), handler, "Quit")
	__rows.append({"button": b, "kind": QUIT})
	return b

## Every row made so far, labelled again in the current language (GameRoot
## calls it when the language changes).
func reword() -> void:
	__relabel()

## A menu row in the game's command look.
## Its node is named `node_name` (a row's name never follows its words, which
## change with the language), else by its words.
static func menu_button(text: String, handler: Callable, node_name := "") -> Button:
	var btn := Button.new()
	btn.name = node_name if node_name != "" else text.replace(" ", "")
	btn.text = text
	btn.focus_mode = Control.FOCUS_NONE
	UiPalette.command_button(btn)
	btn.pressed.connect(handler)
	return btn

func __remember(section: String, key: String, value: Variant) -> void:
	var cfg := ConfigFile.new()
	cfg.load(path)  # a missing file is a fresh one
	cfg.set_value(section, key, value)
	cfg.save(path)

## The Music row carries whether the music plays, for the title's speaker.
func __mark(b: Button, kind: String) -> void:
	if kind == "music":
		b.set_meta(ON_META, __music_on)

func __turned(kind: String) -> void:
	__relabel()
	changed.emit(kind)

func __relabel() -> void:
	var live: Array = []
	for e: Dictionary in __rows:
		var b: Variant = e["button"]
		if is_instance_valid(b):
			(b as Button).text = label(String(e["kind"]))
			__mark(b as Button, String(e["kind"]))
			live.append(e)
	__rows = live
