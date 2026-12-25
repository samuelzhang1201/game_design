class_name EffectsLoudness
extends RefCounted
## How loud the sound effects are, per cent of the loudness their tables give (0: silent).
## The menus' "Sound effects" row cycles screens/ui/balance.csv
## ui_effects_percent_choice_1, _2, …; ui_effects_percent_default is a first run's.
## Every player of an effect names BUS and reads no setting; the flow (GameRoot) turns the
## bus by apply(). Pure but for apply().

## The effects' audio bus (default_bus_layout.tres). The music plays on the master bus.
const BUS := &"Effects"
const KEY := "ui_effects_percent"


static func choices(balance: Dictionary) -> Array[int]:
	return SettingChoices.read(balance, KEY)


## `percent` where it is one of the choices, else a first run's.
static func valid(percent: int, balance: Dictionary) -> int:
	return percent if percent in choices(balance) else int(balance.get(KEY + "_default", 100.0))


static func next_setting(current: int, balance: Dictionary) -> int:
	return SettingChoices.next(current, choices(balance))


static func label(percent: int) -> String:
	if percent <= 0:
		return Words.say(null, null, "ui.settings.effects_off")
	return Words.say(null, null, "ui.settings.effects", {"percent": str(percent)})


static func apply(percent: int) -> void:
	var bus := AudioServer.get_bus_index(BUS)
	AudioServer.set_bus_mute(bus, percent <= 0)
	if percent > 0:
		AudioServer.set_bus_volume_db(bus, linear_to_db(percent / 100.0))
