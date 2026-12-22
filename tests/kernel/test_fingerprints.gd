extends GutTest
## GameState.fingerprints(), the write seal's view of the state: it covers every
## saved field, and a write inside a held object changes that field's hash.

const SuiteData := preload("res://tests/suite_data.gd")

var state: GameState


func before_each() -> void:
	state = SuiteData.campaign(SuiteData.repo(), 44)


## The fields whose hash `write` changes.
func _changed_by(write: Callable) -> Array:
	var was := state.fingerprints()
	write.call()
	var now := state.fingerprints()
	return now.keys().filter(func(f: String) -> bool: return now[f] != was[f])


static func _fields(o: Object) -> Array:
	return o.get_property_list().filter(func(p: Dictionary) -> bool:
		return p["usage"] & PROPERTY_USAGE_SCRIPT_VARIABLE).map(func(p: Dictionary) -> String: return p["name"])


static func _other(v: Variant) -> Variant:
	match typeof(v):
		TYPE_BOOL: return not v
		TYPE_INT: return v + 1
		TYPE_STRING: return v + "x"
		TYPE_ARRAY: return v + ["x"]
		TYPE_DICTIONARY: return v.merged({"x": 1})
	return null


static func _holds_object(v: Variant) -> bool:
	if v is Object:
		return true
	if v is Dictionary:
		return v.keys().any(_holds_object) or v.values().any(_holds_object)
	return v is Array and v.any(_holds_object)


func test_every_saved_field_is_covered() -> void:
	var covered := state.fingerprints()
	for field: String in state.to_dict():
		if field != "version":
			assert_true(covered.has(field), field)


func test_reading_twice_gives_the_same_hashes() -> void:
	assert_eq(_changed_by(func() -> void: state.to_dict()), [])


func test_only_the_four_known_fields_hold_objects() -> void:
	var holding := _fields(state).filter(func(f: String) -> bool:
		return not f in GameState.UNSAVED and _holds_object(state.get(f)))
	holding.sort()
	assert_eq(holding, ["characters", "military_cohorts", "military_rosters", "rng"])


func test_a_write_to_any_field_of_a_held_object_shows() -> void:
	for table: String in ["characters", "military_cohorts", "military_rosters"]:
		var held: Object = (state.get(table) as Dictionary).values()[-1]
		for field: String in _fields(held):
			if table == "military_rosters" and field == "revision":   # a change key, not saved
				continue
			var changed := _changed_by(func() -> void: held.set(field, _other(held.get(field))))
			assert_eq(changed, [table], "%s: %s" % [table, field])


func test_a_draw_shows() -> void:
	assert_eq(_changed_by(func() -> void: state.rng.randf()), ["rng"])


func test_a_nested_write_shows() -> void:
	assert_eq(_changed_by(func() -> void: (state.houses.values()[0] as Dictionary)["x"] = 1), ["houses"])
