extends SessionTest
## BattleStrip: a slip for each battle over the map, and the way back to a reviewed notice.

var strip: BattleStrip


func before_each() -> void:
	strip = load("res://scenes/hud/battle_strip.tscn").instantiate()
	add_child_autofree(strip)
	watch_signals(strip)


func _field(id: int, place: String) -> BattleMapView.Site:
	var site := BattleMapView.Site.new()
	site.id = id
	site.place = place
	return site


func test_one_slip_a_battle_the_oldest_first() -> void:
	strip.show_fields([_field(9, "Weirmouth"), _field(4, "The ford")])
	assert_eq(strip.slips().map(func(slip: Button) -> String: return slip.text), ["Battle at The ford", "Battle at Weirmouth"])
	strip.slips()[1].pressed.emit()
	assert_signal_emitted_with_parameters(strip, "battle_chosen", [9])
	strip.show_fields([])
	assert_eq(strip.slips().size(), 0, "a battle over takes its slip with it")


## The kernel makes the sites anew each time it is asked: the same ones keep their slips.
func test_the_same_battles_told_again_keep_their_slips() -> void:
	strip.show_fields([_field(4, "The ford")])
	var slip := strip.slips()[0]
	strip.show_fields([_field(4, "The ford")])
	assert_same(strip.slips()[0], slip)
	strip.show_fields([_field(4, "Weirmouth")])
	assert_eq(strip.slips()[0].text, "Battle at Weirmouth")


func test_the_way_back_stands_only_while_a_deployment_is_reviewed() -> void:
	assert_false(strip.get_node("%Back").visible)
	strip.review(true)
	strip.show_fields([_field(4, "The ford")])
	assert_true(strip.get_node("%Back").visible)
	strip.get_node("%Back").pressed.emit()
	assert_signal_emitted(strip, "notice_requested")


func test_the_slips_keep_clear_of_the_maps_corners() -> void:
	strip.show_fields([_field(4, "The ford")])
	strip.place_over(Rect2(12, 68, 1256, 600))
	await wait_process_frames(2)
	var slip := strip.slips()[0].get_global_rect()
	assert_gt(slip.position.x, 12.0 + strip.side_px - 1.0)
	assert_lt(slip.end.x, 1268.0 - strip.side_px + 1.0)
	assert_almost_eq(slip.get_center().x, 640.0, 2.0)
