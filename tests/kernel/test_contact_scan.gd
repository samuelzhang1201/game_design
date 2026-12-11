extends GutTest
## BattleContacts.town_contact_at's distance bound (#490, M5): past any two units'
## clearance radii and the touch, no town contact is possible, so the scan stops
## there. Checked against the formula without the bound for every town and foe.

const Corpus := preload("res://tests/state_corpus.gd")


## town_contact as it was before the bound (no early return).
func _unbounded(repo: DataRepository, state: GameState, town: String, f: String) -> String:
	var b: Dictionary = repo.burgs[town]
	var at := ArmyRoute.position_of(repo, state, Units.row(repo, f, state))
	var away := at.distance_to(Vector2(float(b["x"]), float(b["y"])))
	if away <= ArmyTerrain.town_reach_px(repo, b):
		return town
	if ArmyGround.clearance_on(repo):
		var seat := Units.row(repo, ArmyGround.seat_of(repo, state, town), state)
		var r_seat := ArmyGround.max_radius(repo) if seat.is_empty() else ArmyGround.unit_radius(repo, seat)
		var limit := r_seat + ArmyGround.unit_radius(repo, Units.row(repo, f, state)) \
			+ int(repo.bal("army_clearance_touch_m"))
		if roundi(away * float(ArmyRoute.metres_per_pack_px(repo))) <= limit:
			return town
	return ""


func test_the_bound_never_changes_a_town_contact() -> void:
	var contacts := 0
	for name: String in ["opening", "battle"]:
		var repo := Corpus.repo_for(name)
		var s := Corpus.build(name)
		var scan := BattleContacts.contact_scan(repo)
		for f: String in s.foes:
			var at := ArmyRoute.position_of(repo, s, Units.row(repo, f, s))
			for town: String in repo.burgs:
				var want := _unbounded(repo, s, town, f)
				if want != "":
					contacts += 1
				assert_eq(BattleContacts.town_contact_at(repo, s, town, f, at, scan), want, "%s: %s|%s" % [name, town, f])
	assert_gt(contacts, 0, "some foe touches a town")


func test_a_foe_just_past_the_town_reach_still_touches_within_the_radii() -> void:
	var repo := Corpus.repo_for("opening")
	var s := Corpus.build("opening")
	assert_true(ArmyGround.clearance_on(repo), "the pack's clearance is on")
	var f := String(s.foes.keys()[0])
	var town := String(repo.burgs.keys()[0])
	var b: Dictionary = repo.burgs[town]
	var centre := Vector2(float(b["x"]), float(b["y"]))
	var mpp := float(ArmyRoute.metres_per_pack_px(repo))
	var reach_m := ArmyTerrain.town_reach_px(repo, b) * mpp
	for extra_m: float in [1.0, 10.0, 100.0, 1000.0]:
		var place := ArmyRoute.pack_to_metres(repo, centre + Vector2((reach_m + extra_m) / mpp, 0.0))
		s.foes[f]["x_m"] = place.x
		s.foes[f]["y_m"] = place.y
		var at := ArmyRoute.position_of(repo, s, Units.row(repo, f, s))
		assert_eq(BattleContacts.town_contact_at(repo, s, town, f, at), _unbounded(repo, s, town, f), "%d m past the reach" % extra_m)
