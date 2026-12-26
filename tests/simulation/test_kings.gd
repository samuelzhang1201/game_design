extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
const KingPlay := preload("res://tools/balance/king_play.gd")
## Explicit opt-in: every kind of king of tools/balance/king_play.gd reigns, does what his
## kind does, and reigns the same way again on the same seed. Whole reigns are played by
## tools/balance/kings.gd, not here.

const SEED := 3
const MONTHS := 1
## Orders each king gives in his first month whatever the seed.
const HIS_OWN := {"quiet": [], "steward": [], "builder": ["MANOR_BUILD"], "soldier": ["ARMY_RECRUIT"],
	"gentle": ["LAW_SET"], "hard": ["LAW_SET"], "random": [], "mended": [], "dumper": ["MANOR_BUILD"], "warden": [], "asker": ["AID_ASK"], "almoner": ["ROYAL_RELIEF"], "mason": [], "castellan": [], "hirer": [], "raiser": []}


func test_each_king_reigns_and_the_same_seed_gives_the_same_reign(king: String = use_parameters(KingPlay.KINGS + KingPlay.PROBES)) -> void:
	var player := KingPlay.new(SuiteData.loaded())
	var reign := player.play(king, SEED, MONTHS)
	assert_eq(reign["error"], "", king)
	assert_eq((reign["month"] as Array).size(), MONTHS, "%s: a row a month" % king)
	assert_true((reign["year"] as Dictionary).has(str(MONTHS)), "%s: the last month has the fuller row" % king)
	assert_eq(reign["year"][str(MONTHS)]["revolt"], "none", "%s: nobody rises in the first month" % king)
	for code: String in HIS_OWN[king]:
		assert_gt(int((reign["orders"] as Dictionary).get(code, {}).get("given", 0)), 0, "%s gives %s" % [king, code])
	if king == "quiet":
		assert_eq(reign["orders"], {}, "the quiet king gives no order")
	assert_eq(JSON.stringify(player.play(king, SEED, MONTHS)), JSON.stringify(reign), "%s: the same reign again" % king)


func test_an_order_left_out_is_never_given() -> void:
	var player := KingPlay.new(SuiteData.loaded())
	player.without.assign(["LAW_SET"])
	assert_false((player.play("gentle", SEED, MONTHS)["orders"] as Dictionary).has("LAW_SET"))
