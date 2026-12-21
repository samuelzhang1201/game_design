extends GutTest
const Fixture := preload("res://tests/map3d/piece_fixture.gd")
## The mixed fight in the duel driver (Map3DDuelDriver + Map3DDuelScrum):
## both ranks of two opposed infantry sides leave their blocks for the
## fighting zone of their unit pairing, keep their space, pair nearest across
## it.

const SuiteData = preload("res://tests/suite_data.gd")
const ART := {"duel": "STRIKE:ATTACK;SLASH|BLOCK:BLOCK|HIT:HIT|DEATH:DEATH",
	"contact": "ATTACK:0.4;SLASH:0.35;BLOCK:0.25;HIT:0.1"}
const DT := 0.05

var repo: DataRepository
var state: GameState
var ctx: Map3DContext
var unit := 1.0  ## world metres per saved metre
var tune: Dictionary


func before_each() -> void:
	repo = SuiteData.repo()
	repo.army_art["duellist"] = ART
	repo.army_art["bowman"] = {}
	state = GameState.new()
	ctx = Map3DContext.new(repo, {"pack_origin": [0, 0], "m_per_px": 2.0})
	ctx.game.state_fn = func() -> GameState: return state
	unit = ctx.to_world(ArmyRoute.metres_to_pack(repo, Vector2i(1, 0))).distance_to(
		ctx.to_world(ArmyRoute.metres_to_pack(repo, Vector2i.ZERO)))
	tune = Map3DDuelDriver.tune_of(repo)
	for key: String in ["steal", "double", "hit"]:
		tune[key] = 0.0
	tune["open_max"] = 0.0


func _anim(clips := ["GARRISON", "MARCH", "ATTACK", "SLASH", "BLOCK", "HIT", "DEATH"]) -> AnimationPlayer:
	var anim := AnimationPlayer.new()
	var lib := AnimationLibrary.new()
	for name: String in clips:
		var clip := Animation.new()
		clip.length = 1.0
		clip.loop_mode = Animation.LOOP_LINEAR if name in ["GARRISON", "MARCH"] else Animation.LOOP_NONE
		lib.add_animation(name, clip)
	anim.add_animation_library("", lib)
	add_child_autofree(anim)
	return anim


## A battle unit of `n` groups (the first five front, the rest reserve), files
## 4 saved metres apart from `x0`, its front at `y` and its reserve 2 m behind
## (`back`: the way behind it); a figure 2 saved metres tall.
func _piece(n: int, x0: int, y: int, back: int, model := "duellist") -> Map3DPiece:
	var piece := Fixture.battle(null, [], 90)  # facing +y: files along x
	piece.build.model = model
	for i in n:
		var node := Node3D.new()
		add_child_autofree(node)
		var child := Fixture.figure(node, [_anim()])
		child.build.height_m = 2.0 * unit
		var g := Fixture.group(child, i)
		g.role = "front" if i < 5 else "reserve"
		g.count = 100
		g.x_m = x0 + (i % 5) * 4
		g.y_m = y + (0 if i < 5 else back * 2)
		piece.battle.groups.append(g)
	return piece


func _fight(att: Dictionary, def: Dictionary) -> Dictionary:
	state.battles = [{"id": 1, "rounds": 1, "att": att.keys(), "def": def.keys()}]
	var pieces := att.duplicate()
	pieces.merge(def)
	return pieces


func _claimed(piece: Map3DPiece) -> Array:
	return piece.battle.groups.filter(func(g: Map3DPiece.Group) -> bool:
		return (g.figure.build.anims[0] as AnimationPlayer).has_meta("duel"))


func _inside(p: Vector2, area: Dictionary, slack := 1e-4) -> bool:
	var d: Vector2 = p - area["centre"]
	return absf(d.dot(area["along"])) <= float(area["half_len"]) + slack \
		and absf(d.dot(area["across"])) <= float(area["half_depth"]) + slack


## The zone `key`'s figure was dealt to in battle 1 ({} none).
func _zone(driver: Map3DDuelDriver, key: String) -> Dictionary:
	for lane: Dictionary in driver.scrum_lanes(1):
		if key in lane["keys"]:
			return lane["zone"]
	return {}


func test_both_ranks_enter_the_area() -> void:
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_eq(_claimed(a).size() + _claimed(b).size(), 20, "both ranks of both sides, every figure")
	var targets := driver.scrum_targets(1)
	assert_eq(driver.scrum_lanes(1).size(), 1, "one pairing, one zone")
	assert_eq(targets.size(), 20)
	for piece: Map3DPiece in [a, b]:
		for g: Map3DPiece.Group in _claimed(piece):
			var key := "%s:%d" % ["A" if piece == a else "B", g.slot]
			assert_true(_inside(targets[key], _zone(driver, key)), key + " targets inside the area")
			var stand := Map3DBattleGroups.stand_xz(ctx, piece, g)
			assert_almost_eq((g.figure.figure.steps.offset + stand).distance_to(targets[key]), 0.0, 1e-4,
				key + " walks to its target, no step limit")




func test_scrum_figures_keep_their_space() -> void:
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	for i in 300:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	var targets := driver.scrum_targets(1)
	var space := float(tune["space_h"]) * 2.0 * unit
	var keys := targets.keys()
	for i in keys.size():
		for j in range(i + 1, keys.size()):
			assert_gte((targets[keys[i]] as Vector2).distance_to(targets[keys[j]]), space - 1e-3,
				"%s and %s keep their space" % [keys[i], keys[j]])


func test_pairs_are_nearest_across_the_area() -> void:
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_eq(driver.paired_slots("A").size(), 10, "ten a side, all paired")
	assert_true(driver.paired_slots("A").any(func(s: int) -> bool: return s >= 5), "reserves fight too")


func test_scrum_off_keeps_the_front_line() -> void:
	repo.balance["map3d_melee_scrum"] = 0.0
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_eq(driver.scrum_targets(1), {}, "no fighting area")
	assert_false(driver.paired_slots("A").any(func(s: int) -> bool: return s >= 5), "reserves stand guard")


func test_a_withdrawing_unit_walks_back() -> void:
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	for i in 5:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	pieces.erase("B")  # B withdrew
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_eq(driver.scrum_targets(1), {}, "the area is gone")
	for piece: Map3DPiece in [a, b]:
		for g: Map3DPiece.Group in piece.battle.groups:
			var child := g.figure
			assert_false(child.figure.steps.has_offset, "slot %d's offset cleared" % g.slot)
	for g: Map3DPiece.Group in _claimed(a):
		assert_true(g.figure.figure.walking, "A:%d walks back to its slot" % g.slot)
		assert_true(g.figure.figure.steps.step_up, "turned into its way, a long walk")
		g.figure.figure.walking = false
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_eq(_claimed(a).size(), 0, "arrived, every figure is handed back")


func test_a_fall_in_the_scrum_lies_where_it_fought() -> void:
	# Review focus 3: the body lies where it fought; the replacement walks from its own place to the scrum
	var a := _piece(10, 0, 0, -1)
	var b := _piece(6, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	for i in 5:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	var paired := driver.paired_slots("A")
	var free: Array = range(1, 10).filter(func(s: int) -> bool: return not s in paired)
	assert_false(free.is_empty(), "five foes for nine: some A figures wait")
	var removed: int = free[-1]
	var previous: Dictionary = {}
	for g: Map3DPiece.Group in a.battle.groups:
		previous[g.slot] = g.figure
	var kept: Array = previous.keys().filter(func(s: int) -> bool: return s != removed)
	var plan := driver.plan_falls("A", [removed], kept)
	var faller := int(plan[0]["faller"])
	assert_true(faller in paired, "a duellist falls for the removed waiting figure")
	var body: Map3DPiece = previous[faller]
	var fought: Vector2 = body.figure.steps.offset
	var walker: Map3DPiece = previous[removed]
	var bodies := Map3DFall.fall_swap(previous, plan)
	assert_eq(bodies, [body])
	a.battle.groups = a.battle.groups.filter(func(g: Map3DPiece.Group) -> bool: return g.slot != removed)
	for g: Map3DPiece.Group in a.battle.groups:
		g.figure = previous[g.slot]
	driver.fall(body, ART, tune)
	for i in 3:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_true((body.build.anims[0] as AnimationPlayer).has_meta("fallen"))
	assert_eq(body.figure.steps.offset, fought, "the body keeps its scrum offset: it lies where it fought")
	assert_true(walker.figure.steps.step_up, "the replacement walks up turned into its way")
	var key := "A:%d" % faller
	var target: Vector2 = driver.scrum_targets(1)[key]
	assert_true(_inside(target, _zone(driver, key)), "to a point in the area")
	var group: Map3DPiece.Group = a.battle.groups.filter(func(g: Map3DPiece.Group) -> bool: return g.slot == faller)[0]
	assert_almost_eq((walker.figure.steps.offset + Map3DBattleGroups.stand_xz(ctx, a, group)).distance_to(target),
		0.0, float(tune["settle_h"]) * 2.0 * unit + 1e-4, "its offset takes it there from the faller's row")
	assert_true(driver.is_duelling(walker.build.anims[0]))


func test_no_scrum_against_unseen_figures() -> void:
	# Review focus 4: the foe's figures are not drawn (unseen, or a ghost): no scrum, the seen side stands in its block
	var a := _piece(10, 0, 0, -1)
	var pieces := _fight({"A": a}, {"B": null})
	pieces.erase("B")
	pieces[Sighting.GHOST_CODE + "B"] = _piece(10, 0, 8, 1)
	var driver := Map3DDuelDriver.new()
	for i in 5:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_eq(driver.scrum_targets(1), {}, "no fighting area")
	assert_eq(_claimed(a).size(), 0, "nobody is claimed")
	for g: Map3DPiece.Group in a.battle.groups:
		assert_false(g.figure.figure.steps.has_offset, "A:%d stands in its block" % g.slot)


func test_each_pairing_fights_in_its_own_zone_archers_stay_out() -> void:
	# units never fight in front of one another; archers own no lane
	var att := {"A1": _piece(4, 0, 0, -1), "A2": _piece(4, 20, 0, -1), "A3": _piece(4, 40, 0, -1),
		"AR": _piece(4, 60, 0, -1, "bowman")}
	var def := {"B1": _piece(4, 0, 8, 1), "B2": _piece(4, 20, 8, 1)}
	var pieces := _fight(att, def)
	var battles := Map3DDuelDriver.gather(ctx, ctx.game, pieces)
	assert_eq(battles.size(), 1, "one battle record, one gathering")
	var driver := Map3DDuelDriver.new()
	driver.run(battles, DT, true, tune)
	var lanes := driver.scrum_lanes(1)
	assert_eq(lanes.map(func(l: Dictionary) -> String: return "%s|%s" % [l["a"], l["b"]]), ["A1|B1", "A2|B2", "A3|B2"],
		"one zone per opposed pairing; A3, facing no foe, turns to B2")
	var targets := driver.scrum_targets(1)
	assert_eq(targets.size(), 20, "every infantry figure, both sides")
	assert_false(targets.keys().any(func(k: String) -> bool: return k.begins_with("AR:")), "no archer in a zone")
	assert_eq(_claimed(att["AR"]).size(), 0, "the archers keep their block")
	for key: String in targets:
		assert_true(_inside(targets[key], _zone(driver, key)), key + " in its own pairing's zone")
	for i in lanes.size():  # no two zones overlap along the front
		for j in range(i + 1, lanes.size()):
			var zi: Dictionary = lanes[i]["zone"]
			var zj: Dictionary = lanes[j]["zone"]
			var gap := absf(((zi["centre"] as Vector2) - (zj["centre"] as Vector2)).dot(zi["along"]))
			assert_gte(gap + 1e-3, float(zi["half_len"]) + float(zj["half_len"]), "%d and %d apart along the front" % [i, j])
	for p: Dictionary in driver._pairs.values():
		assert_eq(p["figs"][0]["zone"], p["figs"][1]["zone"], "a pair never forms across two zones")
	var zones := driver.scrum.unit_zones()
	assert_eq(zones.keys().size(), 5, "every striking unit has its lane")
	assert_eq((zones["B2"] as Array).size(), 2, "B2 fights in two zones")
	assert_false(zones.has("AR"))


func test_a_unit_standing_off_keeps_its_line() -> void:
	# a unit standing off (kernel) has no lane and stands on its line
	var att := {"A1": _piece(4, 0, 0, -1), "A2": _piece(4, 20, 0, -1)}
	var def := {"B1": _piece(4, 0, 8, 1), "B2": _piece(4, 20, 8, 1)}
	var pieces := _fight(att, def)
	SuiteData.with_standoff(repo)
	var today := state.absolute_day()
	state.battles[0]["standoff"] = true
	state.battles[0]["formed_day"] = {"A1": today - 10, "B1": today - 10, "B2": today - 10, "A2": today}
	var driver := Map3DDuelDriver.new()
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_eq(_claimed(att["A2"]).size(), 0, "the newcomer stands off in its block")
	assert_false(driver.scrum_targets(1).keys().any(func(k: String) -> bool: return k.begins_with("A2:")))
	assert_eq(driver.scrum_lanes(1).map(func(l: Dictionary) -> String: return "%s|%s" % [l["a"], l["b"]]), ["A1|B1", "A1|B2"],
		"B2, its foe standing off, turns to A1")


func test_the_battlefield_is_drawn_between_the_units_lines() -> void:
	# The mixed fight is the ground between the two lines. A's front stands at 0 and B's at 8 (figures 2 tall), but A's saved LINE lies 6
	# behind it (BattleDeployment.line_offset_m, hung as `line_back`): the open ground runs -6..8, so the
	# zone is centred at 1, not at 4 midway between the units as they stand
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	tune.merge({"lane_margin_h": 1.0, "depth_h": 1.5, "space_h": 1.0, "line_clear_h": 0.5}, true)
	var battles := Map3DDuelDriver.gather(ctx, ctx.game, pieces)
	assert_eq(a.battle.line_back, Vector2.ZERO, "no saved place: the line is where it stands")
	a.battle.line_back = Vector2(0, -6) * unit
	var driver := Map3DDuelDriver.new()
	driver.run(battles, DT, true, tune)
	var zone: Dictionary = driver.scrum_lanes(1)[0]["zone"]
	assert_almost_eq((zone["centre"] as Vector2).y, 1.0 * unit, 1e-4)
	# 20 figures a height (2) apart need 80; the front is 16 + a height's margin each side = 20
	# long, so 4 deep (2 heights), inside the 14 - 2 x 1 of ground the lines leave
	assert_almost_eq(float(zone["half_len"]), 10.0 * unit, 1e-4, "never longer than the units' front")
	assert_almost_eq(float(zone["half_depth"]), 2.0 * unit, 1e-4)


func test_a_figure_charges_into_the_fight_and_walks_after() -> void:
	# once the battle starts the figures charge into the fight
	var walking := Fixture.figure(null)
	walking.build.clip_s = 1.0
	walking.build.stride_m = 2.0
	var f := {"key": "A:1", "xz": Vector2.ZERO, "h": 1.0, "scrum": 1, "child": walking}
	var foe := {"key": "B:1", "xz": Vector2(0, 9)}
	var scrum := Map3DDuelScrum.new()
	scrum._pts[1] = {"A:1": Vector2(0, 8), "B:1": Vector2(0, 9)}
	tune["charge_pace"] = 1.6
	assert_true(scrum.aim(f, [foe], tune))
	var child: Map3DPiece = f["child"]
	assert_eq(child.figure.steps.pace, 1.6, "its first walk in")
	assert_true(child.figure.steps.step_up)
	# 8 m at a stride of 2 m a 1 s loop is a walk of 4 s; the charge covers it in 4 / 1.6 = 2.5 s
	child.figure.at = {"xz": Vector2.ZERO, "yaw": 0.0}
	Map3DBattleGroups.walk_figure(repo, Fixture.battle(null), child, Vector2(0, 8), 0.0, 1.0)
	assert_almost_eq(float(child.figure.walk["s"]), 4.0, 1e-5, "the walk as it is given")
	assert_false(scrum.aim(f, [foe], tune), "nothing to re-aim")
	assert_almost_eq(float(child.figure.walk["s"]), 2.5, 1e-5)
	scrum.aim(f, [foe], tune)
	assert_almost_eq(float(child.figure.walk["s"]), 2.5, 1e-5, "quickened once")
	scrum._pts[1]["A:1"] = Vector2(6, 8)
	assert_true(scrum.aim(f, [foe], tune), "a long change re-aims it")
	assert_eq(child.figure.steps.pace, 0.0, "any later walk is at the march's own pace")


func test_a_walking_figure_keeps_its_way_through_small_pushes() -> void:
	# a walk restarted by every small push re-begins its turn into its way, so the figure moved
	# sideways at a slow cadence (a glide); while it walks only a long change re-aims it
	var f := {"key": "A:1", "xz": Vector2.ZERO, "h": 1.0, "scrum": 1, "child": Fixture.figure(null)}
	var foe := {"key": "B:1", "xz": Vector2(0, 5)}
	var scrum := Map3DDuelScrum.new()
	scrum._pts[1] = {"A:1": Vector2(0, 3), "B:1": Vector2(0, 4)}
	assert_true(scrum.aim(f, [foe], tune), "first aim")
	f["child"].figure.walking = true
	scrum._pts[1]["A:1"] = Vector2(0.5, 3)
	assert_false(scrum.aim(f, [foe], tune), "walking: a push shorter than step_max_h waits for its arrival")
	f["child"].figure.walking = false
	assert_true(scrum.aim(f, [foe], tune), "arrived: it takes the new point")
	f["child"].figure.walking = true
	scrum._pts[1]["A:1"] = Vector2(3, 3)
	assert_true(scrum.aim(f, [foe], tune), "a long change re-aims at once")


func test_a_figure_left_waiting_at_its_reach_steps_back() -> void:
	# under the scrum a figure whose partner went mid-turn waited displaced for good
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	var key: String = driver._pairs.keys()[0]
	var x: Dictionary = driver._pairs[key]["figs"][0]
	var foe_slot := int(driver._pairs[key]["figs"][1]["slot"])
	(x["child"] as Map3DPiece).figure.steps.reach_offset = Vector2(0.3, 0.0)  # stepped to its blow's reach
	(x["child"] as Map3DPiece).figure.walking = false
	b.battle.groups = b.battle.groups.filter(func(g: Map3DPiece.Group) -> bool: return g.slot != foe_slot)
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	assert_true(driver.is_duelling(x["anim"]), "its foe gone, it waits in the scrum")
	assert_eq((x["child"] as Map3DPiece).figure.steps.reach_offset, Vector2.ZERO, "back on its point: no reach left on it")
	assert_true((x["child"] as Map3DPiece).figure.walking, "walked there, never slid")


func test_a_wide_battle_fights_where_its_units_stand() -> void:
	# points spread over the whole front sent men tens of metres across a battle of several
	# units a side; a point stays near its stand along the front. A unit facing no foe turns to the nearest
	# every unit the kernel has fighting is seen fighting
	var att := {"A1": _piece(4, 0, 0, -1), "A2": _piece(4, 80, 0, -1)}
	var def := {"B1": _piece(4, 0, 8, 1)}
	var pieces := _fight(att, def)
	var driver := Map3DDuelDriver.new()
	for i in 3:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	var h := 2.0 * unit
	for g: Map3DPiece.Group in (att["A1"] as Map3DPiece).battle.groups:
		var key := "A1:%d" % g.slot
		var along: float = ((driver.scrum_targets(1)[key] as Vector2) - Map3DBattleGroups.stand_xz(ctx, att["A1"], g)).dot(_zone(driver, key)["along"])
		assert_lte(absf(along), float(tune["spread_h"]) * h + float(tune["push_h"]) * h * 3.0 + 1e-4,
			"%s's point stays near its stand along the front" % key)
	assert_false(driver.paired_slots("A2").is_empty(), "the unit 40 heights off turns to B1 and fights")
	for key: String in driver.scrum_targets(1):
		assert_true(_inside(driver.scrum_targets(1)[key], _zone(driver, key), 1e-3), key + " inside its zone")


## A crowd moves a pair whole: the separation pass pushed its two figures in on each other
## (riders 43 m apart by their blows stood at 15), and every turn then moved both out to the
## blow's reach and back.
func test_a_crowd_never_presses_a_pair_together() -> void:
	tune["close_h"] = 0.5  # a pair closer than `space_h`, as the riders' is
	tune["space_h"] = 4.0  # more men than the zone has room for
	var a := _piece(10, 0, 0, -1)
	var b := _piece(10, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	for i in 40:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	var targets := driver.scrum_targets(1)
	var pairs := 0
	for key: String in driver._pairs:
		var ends := key.split("|")
		assert_almost_eq((targets[ends[0]] as Vector2).distance_to(targets[ends[1]]), 0.5 * 2.0 * unit, 1e-2 * unit, key)
		pairs += 1
	assert_eq(pairs, 10)


## A turn measures its step to its blow's reach from where its figures stand NOW: a stand that
## moves under a running turn (the line closes up, a day turns) left the turn reading the old
## one, and both figures were moved a whole figure height (`step_max_h`) in the guard.
func test_a_running_turn_follows_its_figures_stands() -> void:
	var a := _piece(1, 0, 0, -1)
	var b := _piece(1, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	a.battle.groups[0].x_m = 6
	driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	var turn: Dictionary = driver._pairs["A:0|B:0"]["turn"]
	var f: Dictionary = turn["sf"] if turn["sf"]["code"] == "A" else turn["df"]
	assert_almost_eq((f["xz"] as Vector2).distance_to(Map3DBattleGroups.stand_xz(ctx, a, a.battle.groups[0])), 0.0, 1e-4,
		"the turn's figure stands where the unit's does")


## A figure given another foe turns to him though its point has not moved.
func test_a_settled_figure_turns_to_a_new_foe() -> void:
	var scrum := Map3DDuelScrum.new()
	scrum._pts[1] = {"A:0": Vector2.ZERO, "B:0": Vector2(0, -2), "B:1": Vector2(2, 0)}
	var f := {"key": "A:0", "scrum": 1, "xz": Vector2.ZERO, "h": 2.0, "art": ART, "child": Fixture.figure(null)}
	scrum.aim(f, [{"key": "B:0", "xz": Vector2(0, -2)}], tune)
	var yaw: float = f["child"].figure.steps.yaw
	assert_false(scrum.aim(f, [{"key": "B:0", "xz": Vector2(0, -2)}], tune), "the same foe: nothing changes")
	assert_true(scrum.aim(f, [{"key": "B:1", "xz": Vector2(2, 0)}], tune), "another foe: it turns")
	assert_almost_eq(absf(angle_difference(yaw, float(f["child"].figure.steps.yaw))), PI / 2.0, 1e-4)
	tune["turn_deg"] = 100.0
	assert_false(scrum.aim(f, [{"key": "B:0", "xz": Vector2(0, -2)}], tune), "under the table's `turn_deg` it stands as it is")


## Its MARCH treads fore and aft only: a side step wider than `side_h` is walked, turned into its way.
func test_a_wide_side_step_is_walked_not_slid() -> void:
	var scrum := Map3DDuelScrum.new()
	var tune := {"step_max_h": 1.0, "settle_h": 0.05, "side_h": 0.15}
	for case: Array in [[Vector2(0.5, 0.0), true, "half a height across"], [Vector2(0.1, 0.0), false, "a nudge across"],
			[Vector2(0.0, -0.5), false, "half a height toward its foe"]]:
		var stood := Fixture.figure(null)
		stood.figure.steps.has_offset = true
		var f := {"key": "A:0", "scrum": 1, "xz": Vector2.ZERO, "h": 1.0, "art": ART, "child": stood}
		scrum._pts = {1: {"A:0": case[0]}}
		assert_true(scrum.aim(f, [{"key": "B:0", "xz": case[0] + Vector2(0, -2)}], tune))
		assert_eq(stood.figure.steps.step_up, case[1], case[2])
		assert_eq(stood.figure.steps.step_facing, not case[1], case[2])


## A zone with no room for everyone's space comes to rest: its figures shuffled about in it,
## gliding from one near point to the next, for as long as they fought.
func test_a_crowded_zone_comes_to_rest() -> void:
	tune["close_h"] = 0.5
	tune["space_h"] = 4.0
	var a := _piece(7, 0, 0, -1)
	var b := _piece(6, 0, 8, 1)
	var pieces := _fight({"A": a}, {"B": b})
	var driver := Map3DDuelDriver.new()
	for i in int(tune["settle_passes"]) + 1:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	var rest := driver.scrum_targets(1).duplicate()
	for i in 30:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), DT, true, tune)
	for key: String in rest:
		assert_almost_eq((driver.scrum_targets(1)[key] as Vector2).distance_to(rest[key]), 0.0, 1e-3 * unit, key)


## A crowded fight of ten pairs, stepped `frames` frames of `dt` s: its driver and its pieces.
func _crowd(frames: int, dt: float) -> Array:
	tune["close_h"] = 0.5
	tune["space_h"] = 4.0  # more men than the zone has room for: every pass moves them
	var pieces := _fight({"A": _piece(10, 0, 0, -1)}, {"B": _piece(10, 0, 8, 1)})
	var driver := Map3DDuelDriver.new()
	for i in frames:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, pieces), dt, true, tune)
	return [driver, pieces]


## The crowd finds its room on the clock: Space stops it with everything else.
func test_a_paused_crowd_holds_still() -> void:
	var crowd := _crowd(5, 1.0 / 60.0)
	var driver: Map3DDuelDriver = crowd[0]
	var held := driver.scrum_targets(1).duplicate()
	for i in 30:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, crowd[1]), 1.0 / 60.0, false, tune)
	for key: String in held:
		assert_almost_eq((driver.scrum_targets(1)[key] as Vector2).distance_to(held[key]), 0.0, 1e-4 * unit, key)
	for i in 5:
		driver.run(Map3DDuelDriver.gather(ctx, ctx.game, crowd[1]), 1.0 / 60.0, true, tune)
	assert_true(held.keys().any(func(key: String) -> bool:
		return (driver.scrum_targets(1)[key] as Vector2).distance_to(held[key]) > 0.01 * unit), "and goes on with the clock")


## The same time gives a crowd the same passes, and so the same rest, whatever the frame rate.
func test_a_crowd_settles_by_time_not_by_frames() -> void:
	for fps: int in [20, 30, 60, 120]:
		var crowd := _crowd(fps / 2, 1.0 / fps)
		var driver: Map3DDuelDriver = crowd[0]
		for row: Array in driver.scrum._passes[1].values():
			assert_almost_eq(float(row[1]), float(tune["pass_rate"]) / 2.0, 1.0, "half a second's passes at %d fps" % fps)
		for i in fps / 2 + 1:
			driver.run(Map3DDuelDriver.gather(ctx, ctx.game, crowd[1]), 1.0 / fps, true, tune)
		var rest := driver.scrum_targets(1).duplicate()
		for i in fps / 2:
			driver.run(Map3DDuelDriver.gather(ctx, ctx.game, crowd[1]), 1.0 / fps, true, tune)
		for key: String in rest:
			assert_almost_eq((driver.scrum_targets(1)[key] as Vector2).distance_to(rest[key]), 0.0, 1e-3 * unit,
				"%s at rest after `settle_passes` at %d fps" % [key, fps])


## A pair out of its zone over two edges at once is brought in whole at once, not an edge a frame.
func test_a_pair_in_a_corner_is_held_inside_at_once() -> void:
	var zone := {"centre": Vector2.ZERO, "along": Vector2.RIGHT, "across": Vector2.DOWN, "half_len": 5.0, "half_depth": 2.0}
	var pts := {"a": Vector2(5.5, 1.5), "b": Vector2(4.5, 2.5)}
	Map3DDuelScrum.hold(pts, [["a|b", "a", "b", Vector2(-0.5, 0.5), Vector2(5.0, 2.0)]], {"a": "b", "b": "a"},
		{"z": zone}, {"a": "z", "b": "z"})
	assert_almost_eq(pts["a"], Vector2(5.0, 1.0), Vector2.ONE * 1e-5)
	assert_almost_eq(pts["b"], Vector2(4.0, 2.0), Vector2.ONE * 1e-5)
