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
	if v is StateRecord:   # a part that may be missing
		return null
	if StateRecord.holds_records(v) and v.is_empty():
		var more: Array = v.duplicate()
		more.append(v.get_typed_script().new())
		return more
	if StateRecord.holds_records(v):   # it takes nothing but records: one goes
		var fewer: Variant = v.duplicate()
		fewer.erase(fewer.keys()[0] if fewer is Dictionary else fewer[0])
		return fewer
	match typeof(v):
		TYPE_BOOL: return not v
		TYPE_INT, TYPE_FLOAT: return v + 1
		TYPE_STRING: return v + "x"
		TYPE_ARRAY: return v.slice(1) if v.is_typed() else v + ["x"]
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


func test_only_the_known_fields_hold_objects() -> void:
	var holding := _fields(state).filter(func(f: String) -> bool:
		return not f in GameState.UNSAVED and _holds_object(state.get(f)))
	holding.sort()
	assert_eq(holding, ["ai_hosts", "characters", "event_state", "foes", "hazards", "law_decree", "law_in_force",
		"military_cohorts", "military_events", "military_rosters", "regiments", "relationships", "rng", "town_stock", "war_plans"])


func test_a_write_to_any_field_of_a_held_object_shows() -> void:
	for table: String in ["characters", "military_cohorts", "military_rosters"]:
		_assert_every_write_shows(table, (state.get(table) as Dictionary).values()[-1])


func test_a_write_to_any_field_of_a_tie_shows() -> void:
	_assert_every_write_shows("relationships", state.relationships[-1])


func test_a_write_to_any_field_of_the_war_plans_shows() -> void:
	var plans := WarPlans.edit_of(state)
	var piece := WarPlans.Piece.new()
	var stroke := WarPlans.Stroke.new()
	stroke.pts = [Vector2i(1, 2), Vector2i(3, 4)]
	plans.pieces["p1"] = piece
	plans.strokes["s2"] = stroke
	_assert_every_write_shows("war_plans", piece)
	assert_eq(_changed_by(func() -> void: stroke.pts[0] = Vector2i(5, 6)), ["war_plans"], "one point moved")
	_assert_every_write_shows("war_plans", stroke)
	_assert_every_write_shows("war_plans", plans)   # last: it empties the two tables


func test_a_write_to_any_field_of_a_draft_shows() -> void:
	var draft := WarDraft.new()
	draft.hold = WarDraft.Hold.new()
	draft.waypoints_m = [Vector2i(1, 2)]
	state.war_drafts["r1"] = draft
	_assert_every_write_shows("war_drafts", draft.hold)
	_assert_every_write_shows("war_drafts", draft)


## Writes every saved field of `held`, one at a time: each shows in the hash of `field_of_state` alone.
func _assert_every_write_shows(field_of_state: String, held: Object) -> void:
	for field: String in _fields(held):
		if field in ["revision", "__shared"] and held is StateRecord:   # not saved
			continue
		var changed := _changed_by(func() -> void: held.set(field, _other(held.get(field))))
		assert_eq(changed, [field_of_state], "%s: %s" % [field_of_state, field])


func test_a_draw_shows() -> void:
	assert_eq(_changed_by(func() -> void: state.rng.randf()), ["rng"])


func test_a_nested_write_shows() -> void:
	assert_eq(_changed_by(func() -> void: (state.houses.values()[0] as Dictionary)["x"] = 1), ["houses"])
