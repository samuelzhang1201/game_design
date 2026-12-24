# tests/ledger3d/test_ledger_galaxy_layout.gd
extends GutTest
const SuiteData := preload("res://tests/suite_data.gd")
## Where the galaxy's stars stand.

var repo: DataRepository


func before_each() -> void:
	repo = SuiteData.repo()


## A star of one type in one cluster.
func _star(id: String, cluster := "", folds := 0, home_id := "") -> LedgerPicture.Star:
	var star := LedgerPicture.Star.new()
	star.id = id
	star.type = id.get_slice(":", 0)
	star.cluster = cluster
	star.home_id = home_id
	if folds > 0:
		star.folds["manor"] = folds
	return star


func _picture() -> LedgerPicture:
	var picture := LedgerPicture.new()
	for i in 6:
		picture.stars.append(_star("character:c%d" % i, "court"))
	for i in 4:
		picture.stars.append(_star("regiment:r%d" % i, "war"))
	picture.stars.append(_star("province:p", "economy", 9))
	picture.stars.append(_star("manor:1", "economy", 0, "province:p"))
	for ends: Array in [["character:c0", "character:c1"], ["character:c1", "regiment:r0"], ["manor:1", "province:p"]]:
		var l := LedgerLink.new()
		l.move(ends[0], ends[1])
		picture.links.append(l)
	return picture


func test_one_snapshot_always_lays_out_the_same_way() -> void:
	var a := LedgerGalaxyLayout.new()
	var b := LedgerGalaxyLayout.new()
	a.setup(repo, _picture())
	b.setup(repo, _picture())
	a.step(40)
	b.step(40)
	for id: String in a.pos:
		assert_eq(a.pos[id], b.pos[id], id)


func test_a_star_keeps_its_place_across_a_snapshot() -> void:
	var lay := LedgerGalaxyLayout.new()
	lay.setup(repo, _picture())
	lay.step(lay.passes_left)
	var before: Dictionary = lay.pos.duplicate()
	lay.setup(repo, _picture())
	for id: String in before:
		assert_eq(lay.pos[id], before[id], "kept: " + id)
	assert_eq(lay.passes_left, 0, "the same stars: nothing settles again (final review I1b)")


func test_a_new_star_starts_round_its_home() -> void:
	var lay := LedgerGalaxyLayout.new()
	var picture := _picture()
	lay.setup(repo, picture)
	lay.step(lay.passes_left)
	picture.stars.append(_star("manor:2", "economy", 0, "province:p"))
	lay.setup(repo, picture)
	var d := (lay.pos["manor:2"] as Vector3).distance_to(lay.pos["province:p"])
	assert_lt(d, 3.0 * repo.bal("ledger_galaxy_rest_m"), "a newly opened manor appears by its province")


func test_a_pinned_star_stays_where_it_is_held() -> void:
	var lay := LedgerGalaxyLayout.new()
	lay.setup(repo, _picture())
	lay.pin("character:c0", Vector3(1, 2, 3))
	lay.step(20)
	assert_eq(lay.pos["character:c0"], Vector3(1, 2, 3))


func test_the_clusters_settle_apart() -> void:
	var s := SuiteData.campaign(repo, 42)
	var g := Ledger.galaxy(repo, s, {})
	var lay := LedgerGalaxyLayout.new()
	lay.setup(repo, g)
	lay.step(lay.passes_left)
	var sums := {}
	var counts := {}
	for n in g.stars:
		var c := n.cluster
		sums[c] = (sums.get(c, Vector3.ZERO) as Vector3) + (lay.pos[n.id] as Vector3)
		counts[c] = int(counts.get(c, 0)) + 1
	var mid := {}
	for c: String in sums:
		mid[c] = (sums[c] as Vector3) / float(counts[c])
	var spread := {}
	for n in g.stars:
		var c := n.cluster
		spread[c] = float(spread.get(c, 0.0)) + (lay.pos[n.id] as Vector3).distance_to(mid[c]) / float(counts[c])
	for a: String in mid:
		for b: String in mid:
			if a < b:
				assert_gt((mid[a] as Vector3).distance_to(mid[b]), float(spread[a]) + float(spread[b]) * 0.5,
					"%s and %s read as two clusters" % [a, b])
	assert_true(lay.settled())


## A star repels another cluster's only ledger_galaxy_cross_repel as hard, so
## the clusters settle nearer (they still read apart, above), and a hub's
## springs lengthen with its links so no two stars' drawn discs touch.
func test_other_clusters_push_less_and_no_court_discs_touch() -> void:
	assert_lt(repo.bal("ledger_galaxy_cross_repel"), 1.0, "another cluster's stars push less")
	var s := SuiteData.campaign(repo, 42)
	var g := Ledger.galaxy(repo, s, {})
	var lay := LedgerGalaxyLayout.new()
	lay.setup(repo, g)
	lay.step(lay.passes_left)
	var deg := {}
	for l in g.links:
		for e: String in [l.from, l.to]:
			deg[e] = int(deg.get(e, 0)) + 1
	var court: Array[String] = []
	var by := {}
	for n in g.stars:
		by[n.id] = n
		if n.cluster == "court":
			court.append(n.id)
	var draw := repo.bal("ledger_star_draw_scale")
	for a in court.size():
		for b in range(a + 1, court.size()):
			var ra := LedgerGalaxyLayout.size_of(repo, by[court[a]], int(deg.get(court[a], 0))) * draw
			var rb := LedgerGalaxyLayout.size_of(repo, by[court[b]], int(deg.get(court[b], 0))) * draw
			assert_gt((lay.pos[court[a]] as Vector3).distance_to(lay.pos[court[b]]), ra + rb,
				"%s and %s do not touch" % [court[a], court[b]])


func test_a_star_is_sized_by_its_kind() -> void:
	var pool := LedgerGalaxyLayout.size_of(repo, _star("gold"), 30)
	assert_eq(pool, repo.bal("ledger_star_pool"), "a pool is one fixed size")
	var small := LedgerGalaxyLayout.size_of(repo, _star("character"), 1)
	var big := LedgerGalaxyLayout.size_of(repo, _star("character"), 16)
	assert_lt(small, big, "more links, a bigger star")
	var prov := LedgerGalaxyLayout.size_of(repo, _star("province", "", 36), 1)
	assert_gt(prov, small, "a province grows with what it folds")
	assert_lte(LedgerGalaxyLayout.size_of(repo, _star("province", "", 9999), 999),
		repo.bal("ledger_star_max"))


## The budget: a frame's share of the settle runs at least one pass
## and never starts one it cannot finish inside the budget — with no budget
## to spare it runs exactly one, with room for all it settles the chart.
func test_a_frame_never_starts_a_pass_past_its_budget() -> void:
	var picture := _picture()
	var lay := LedgerGalaxyLayout.new()
	lay.setup(repo, picture)
	var total := lay.passes_left
	assert_eq(lay.step_within(0.0), 1, "no budget to spare: one pass")
	assert_eq(lay.passes_left, total - 1)
	var ran := lay.step_within(1.0e9)
	assert_eq(ran, total - 1, "room for every pass: the rest")
	assert_true(lay.settled())
	assert_eq(lay.step_within(1.0e9), 0, "a settled chart runs nothing")



## A redraw whose stars are the drawn ones keeps every
## place and runs no pass; one that adds a star keeps the survivors where
## they stood and runs only ledger_galaxy_resettle_passes, never the full
## settle; a chart still settling keeps the passes it had left.
func test_a_changed_redraw_keeps_the_survivors_and_settles_briefly() -> void:
	var lay := LedgerGalaxyLayout.new()
	var picture := _picture()
	lay.setup(repo, picture)
	assert_eq(lay.passes_left, int(repo.bal("ledger_galaxy_passes")), "the first draw settles fully")
	lay.step(lay.passes_left)
	var before: Dictionary = lay.pos.duplicate()
	picture.stars.append(_star("manor:2", "economy", 0, "province:p"))
	lay.setup(repo, picture)
	for id: String in before:
		assert_eq(lay.pos[id], before[id], "a survivor keeps its place: " + id)
	assert_eq(lay.passes_left, int(repo.bal("ledger_galaxy_resettle_passes")), "a short settle")
	assert_lt(repo.bal("ledger_galaxy_resettle_passes"), repo.bal("ledger_galaxy_passes"))
	lay.step(5)
	var left := lay.passes_left
	lay.setup(repo, picture)
	assert_eq(lay.passes_left, left, "the same stars mid-settle: the settle goes on, not again")


func test_a_pin_on_a_settled_chart_runs_a_share_of_the_settle() -> void:
	var lay := LedgerGalaxyLayout.new()
	lay.setup(repo, _picture())
	lay.step(lay.passes_left)
	lay.pin("character:c0", Vector3(1, 2, 3))
	assert_eq(lay.passes_left, int(repo.bal("ledger_galaxy_passes") * repo.bal("ledger_galaxy_pin_share")))


## Past ledger_galaxy_grid_min_stars a pass repels only
## pairs within ledger_galaxy_repel_cutoff_m (a uniform grid). With a cut-off
## wider than the chart it is the all-pairs pass; it stays deterministic; and
## the realm's clusters still settle apart.
func test_the_grid_pass_is_the_all_pairs_pass_within_its_reach() -> void:
	var s := SuiteData.campaign(repo, 42)
	var g := Ledger.galaxy(repo, s, {})
	repo.balance["ledger_galaxy_grid_min_stars"] = float(g.stars.size() + 1)
	var a := LedgerGalaxyLayout.new()
	a.setup(repo, g)
	a.step(20)
	repo.balance["ledger_galaxy_grid_min_stars"] = 0.0
	repo.balance["ledger_galaxy_repel_cutoff_m"] = 100000.0
	var b := LedgerGalaxyLayout.new()
	b.setup(repo, g)
	b.step(20)
	for id: String in a.pos:
		assert_almost_eq(b.pos[id], a.pos[id], Vector3.ONE * 1e-3, id)


func test_the_grid_layout_is_deterministic() -> void:
	repo.balance["ledger_galaxy_grid_min_stars"] = 0.0
	var s := SuiteData.campaign(repo, 42)
	var g := Ledger.galaxy(repo, s, {})
	var a := LedgerGalaxyLayout.new()
	var b := LedgerGalaxyLayout.new()
	a.setup(repo, g)
	b.setup(repo, g)
	a.step(30)
	b.step(30)
	for id: String in a.pos:
		assert_eq(a.pos[id], b.pos[id], id)


func test_the_grid_layout_still_separates_the_clusters() -> void:
	repo.balance["ledger_galaxy_grid_min_stars"] = 0.0
	var s := SuiteData.campaign(repo, 42)
	var all := {}
	for code: String in MapOwnership.provinces_of(repo, s, repo.resolve_realm("player_realm")):
		all[code] = true
	var g := Ledger.galaxy(repo, s, all)
	var lay := LedgerGalaxyLayout.new()
	lay.setup(repo, g)
	lay.step(lay.passes_left)
	var sums := {}
	var counts := {}
	for n in g.stars:
		var c := n.cluster
		sums[c] = (sums.get(c, Vector3.ZERO) as Vector3) + (lay.pos[n.id] as Vector3)
		counts[c] = int(counts.get(c, 0)) + 1
	var mid := {}
	for c: String in sums:
		mid[c] = (sums[c] as Vector3) / float(counts[c])
	var spread := {}
	for n in g.stars:
		var c := n.cluster
		spread[c] = float(spread.get(c, 0.0)) + (lay.pos[n.id] as Vector3).distance_to(mid[c]) / float(counts[c])
	for a: String in mid:
		for b: String in mid:
			if a < b:
				assert_gt((mid[a] as Vector3).distance_to(mid[b]), float(spread[a]) + float(spread[b]),
					"%s and %s read as two clusters with every province open" % [a, b])
	# and the stars of a cluster do not collapse onto one another
	var ids: Array = lay.pos.keys()
	var close := 0
	for i in ids.size():
		for j in range(i + 1, ids.size()):
			if (lay.pos[ids[i]] as Vector3).distance_to(lay.pos[ids[j]]) < repo.bal("ledger_star_min"):
				close += 1
	@warning_ignore("integer_division")
	assert_lt(close, ids.size() / 20, "hardly any two stars on top of each other")
