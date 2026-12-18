class_name TemplateVoicer
extends RefCounted

static func render_outcomes(report: TickReport, state: GameState, data: DataRepository) -> Array:
	var lines: Array = []
	var chancellor := _speaker_for_seat("chancellor", state)
	for o in report.outcomes:
		lines.append({"speaker": chancellor["name"], "text": _line(data,
			"outcome_" + o["action_code"], chancellor["traits"], report.tick,
			{"label": Words.text(data, state, o["notes"])})})
	return lines

static func _speaker_for_seat(seat: String, state: GameState) -> Dictionary:
	if state.council.has(seat):
		var c: Character = state.characters[state.council[seat]]
		return {"name": c.display_name, "traits": c.traits}
	return {"name": Words.say(null, null, "ui.speaker.clerk"), "traits": []}

## A template line for `key` in the current language (data/council/templates.csv,
## mirrored into the translation table: Words.data_line): a row tinted by one of
## the speaker's traits when there is one, else a generic row, picked by the
## tick; its {…} filled from the realm names and `vars`.
static func line_for(data: DataRepository, key: String, speaker_traits: Array,
		tick: int, vars: Dictionary = {}) -> String:
	var generic: Array = []
	var tinted: Array = []
	for row: Dictionary in data.templates:
		if row["key"] != key:
			continue
		if row["trait"] == "":
			generic.append(row)
		elif row["trait"] in speaker_traits:
			tinted.append(row)
	var pool := tinted if not tinted.is_empty() else generic
	if pool.is_empty():
		return "[missing template: %s]" % key
	# Realm labels ride along with {season}/{year} so a template can name a
	# kingdom as {raider_realm} rather than spelling this map's name. Caller
	# vars win, so a beat can still override one.
	var all_vars := data.realm_vars()
	all_vars.merge(vars, true)
	return Words.data_line(data, pool[tick % pool.size()], "text").format(all_vars)

static func _line(data: DataRepository, key: String, speaker_traits: Array,
		tick: int, vars: Dictionary) -> String:
	return line_for(data, key, speaker_traits, tick, vars)
